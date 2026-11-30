import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Prevent credentials being forwarded to another origin by HTTP redirects.
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

enum WidgetNetwork {
    private struct Dashboard: Decodable { let totalBalance: Double }
    private struct LogPage: Decodable { let total: Int; let items: [Snapshot.Log] }
    private struct LogMeta: Decodable {
        struct Summary: Decodable { let totalCost: Double? }
        let summary: Summary?
    }

    static func fetch(_ credentials: WidgetSession, now: Date = .now,
                      timeZone: TimeZone = .current) async throws -> Snapshot {
        guard let base = URL(string: credentials.server),
              ["https", "http"].contains(base.scheme ?? ""), base.host != nil,
              base.user == nil, base.password == nil, base.query == nil, base.fragment == nil else { throw URLError(.badURL) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let token = credentials.token
        let deadline = ProcessInfo.processInfo.systemUptime + 20
        @Sendable func get(_ path: String, query: [URLQueryItem] = []) async throws -> Data {
            try Task.checkCancellation()
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { throw URLError(.timedOut) }
            guard var parts = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false) else { throw URLError(.badURL) }
            if !query.isEmpty { parts.queryItems = query }
            guard let url = parts.url else { throw URLError(.badURL) }
            var request = URLRequest(url: url, timeoutInterval: min(8, remaining))
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse,
                  (200..<300).contains(response.statusCode) else { throw URLError(.badServerResponse) }
            return data
        }
        let formatter = ISO8601DateFormatter()
        let end = Date(timeIntervalSince1970: floor(now.timeIntervalSince1970))
        let calendar = Snapshot.dayCalendar(in: timeZone)
        let start = calendar.startOfDay(for: end)
        guard let priorClock = calendar.date(byAdding: .day, value: -1, to: end) else { throw URLError(.cannotParseResponse) }
        let earlier = calendar.startOfDay(for: priorClock)
        let priorEnd = min(priorClock, start)
        guard let week = calendar.dateInterval(of: .weekOfYear, for: end),
              let priorWeekEnd = calendar.date(byAdding: .day, value: -7, to: end),
              let priorWeek = calendar.dateInterval(of: .weekOfYear, for: priorWeekEnd) else { throw URLError(.cannotParseResponse) }
        async let dashboard = get("api/stats/dashboard", query: [.init(name: "view", value: "summary")])
        async let sites = get("api/sites")

        @Sendable func totalCost(_ from: Date, _ to: Date) async -> Double? {
            guard from < to else { return 0 }
            let dateFormatter = ISO8601DateFormatter()
            let query: [URLQueryItem] = [
                .init(name: "view", value: "meta"),
                .init(name: "from", value: dateFormatter.string(from: from)),
                .init(name: "to", value: dateFormatter.string(from: to)),
            ]
            guard let data = try? await get("api/stats/proxy-logs", query: query),
                  let cost = (try? JSONDecoder().decode(LogMeta.self, from: data))?.summary?.totalCost,
                  cost.isFinite else { return nil }
            return cost
        }

        // Read a bounded number of pages. Never present a partial page as a total.
        @Sendable func period(_ from: Date, _ to: Date) async throws -> Snapshot.Period? {
            guard from < to else { return Snapshot.Period.make([], from: from, to: to) }
            let formatter = ISO8601DateFormatter()
            var logs: [Snapshot.Log] = []
            var ids = Set<Int>()
            let pageSize = 100
            let maxRows = 12_000
            var expectedTotal: Int?
            for offset in stride(from: 0, to: maxRows, by: pageSize) {
                let query: [URLQueryItem] = [
                    .init(name: "view", value: "query"), .init(name: "limit", value: String(pageSize)),
                    .init(name: "offset", value: String(offset)), .init(name: "from", value: formatter.string(from: from)),
                    .init(name: "to", value: formatter.string(from: to))]
                let response: Data
                do { response = try await get("api/stats/proxy-logs", query: query) }
                catch let error as URLError where error.code != .cancelled && expectedTotal != nil {
                    return expectedTotal.map(Snapshot.Period.countOnly)
                }
                let page = try JSONDecoder().decode(LogPage.self, from: response)
                let total = page.total
                let rows = page.items
                guard total >= 0, rows.count <= pageSize else { throw URLError(.cannotParseResponse) }
                if let expectedTotal, expectedTotal != total { return .countOnly(expectedTotal) }
                expectedTotal = total
                guard total <= maxRows else { return .countOnly(total) }
                for log in rows where ids.insert(log.id).inserted { logs.append(log) }
                if offset + rows.count >= total {
                    guard logs.count == total, logs.allSatisfy({ $0.date.map { $0 >= from && $0 < to } ?? false }) else { return .countOnly(total) }
                    return Snapshot.Period.make(logs, from: from, to: to)
                }
                if rows.count < pageSize { return .countOnly(total) }
            }
            return nil
        }
        @Sendable func requestCount(_ from: Date, _ to: Date) async -> Int? {
            guard from < to else { return 0 }
            struct Count: Decodable { let total: Int }
            let formatter = ISO8601DateFormatter()
            let query: [URLQueryItem] = [
                .init(name: "view", value: "query"), .init(name: "limit", value: "1"),
                .init(name: "offset", value: "0"), .init(name: "from", value: formatter.string(from: from)),
                .init(name: "to", value: formatter.string(from: to)),
            ]
            guard let data = try? await get("api/stats/proxy-logs", query: query),
                  let count = (try? JSONDecoder().decode(Count.self, from: data))?.total, count >= 0 else { return nil }
            return count
        }
        async let todayCost = totalCost(start, end)
        async let yesterdayCost = totalCost(earlier, priorEnd)
        async let thisWeek = requestCount(week.start, end)
        async let lastWeek = requestCount(priorWeek.start, priorWeekEnd)
        async let yesterday = try? period(earlier, priorEnd)
        var current = try await period(start, end)
        var previous = await yesterday
        // The server summary covers the entire window independently of log pagination.
        if let cost = await todayCost { current?.estimatedCost = cost }
        if let cost = await yesterdayCost { previous?.estimatedCost = cost }
        let balance = try JSONDecoder().decode(Dashboard.self, from: await dashboard).totalBalance
        let siteBalances = (try? JSONDecoder().decode([Snapshot.SiteBalance].self, from: await sites))
            .map(Snapshot.SiteBalance.top)
        return Snapshot(generatedAt: formatter.string(from: end), walletBalance: balance,
                        current: current, previous: previous,
                        historyLimited: current?.requestSeries.isEmpty ?? true, walletHistory: nil,
                        siteBalances: siteBalances, dayStart: start, weekStart: week.start,
                        weekRequests: await thisWeek, priorWeekRequests: await lastWeek)
    }

    @MainActor static func refresh(group: String) async throws {
        guard let credentials = WidgetSession.read(group: group) else { throw URLError(.userAuthenticationRequired) }
        let snapshot = try await fetch(credentials)
        guard let current = WidgetSession.read(group: group), current.server == credentials.server,
              current.token == credentials.token, let defaults = UserDefaults(suiteName: group) else { return }
        let cached = defaults.string(forKey: "metapim.snapshot").flatMap {
            try? JSONDecoder().decode(Snapshot.self, from: Data($0.utf8))
        }
        if let cached, cached.generatedAt > snapshot.generatedAt { return }
        let history = snapshot.walletBalance.map {
            Snapshot.updatedBalanceHistory(cached?.walletHistory, point: .init(at: snapshot.generatedAt, balance: $0))
        }
        let saved = Snapshot(generatedAt: snapshot.generatedAt, walletBalance: snapshot.walletBalance,
                             current: snapshot.current, previous: snapshot.previous,
                             historyLimited: snapshot.historyLimited, walletHistory: history,
                             siteBalances: snapshot.siteBalances, dayStart: snapshot.dayStart, weekStart: snapshot.weekStart,
                             weekRequests: snapshot.weekRequests, priorWeekRequests: snapshot.priorWeekRequests)
        let data = try JSONEncoder().encode(saved)
        defaults.set(String(decoding: data, as: UTF8.self), forKey: "metapim.snapshot")
    }
}
