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
        let summary: Snapshot.DailySummary?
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
        async let dashboard = get("api/stats/dashboard", query: [.init(name: "view", value: "summary")])
        async let sites = get("api/sites")

        @Sendable func dailySummary(_ from: Date, _ to: Date) async -> Snapshot.DailySummary? {
            guard from < to else { return .init(totalCount: 0, successCount: 0, failedCount: 0, totalCost: 0) }
            let dateFormatter = ISO8601DateFormatter()
            let query: [URLQueryItem] = [
                .init(name: "view", value: "meta"),
                .init(name: "from", value: dateFormatter.string(from: from)),
                .init(name: "to", value: dateFormatter.string(from: to)),
            ]
            guard let data = try? await get("api/stats/proxy-logs", query: query) else { return nil }
            return (try? JSONDecoder().decode(LogMeta.self, from: data))?.summary
        }

        let weekStart = calendar.dateInterval(of: .weekOfYear, for: start)?.start ?? start
        let todayIndex = calendar.dateComponents([.day], from: weekStart, to: start).day ?? 0
        @Sendable func earlierWeek() async -> [Snapshot.DailySummary?] {
            await withTaskGroup(of: (Int, Snapshot.DailySummary?).self) { group in
                for index in 0..<min(7, max(0, todayIndex)) {
                    guard let from = calendar.date(byAdding: .day, value: index, to: weekStart),
                          let to = calendar.date(byAdding: .day, value: index + 1, to: weekStart) else { continue }
                    group.addTask { (index, await dailySummary(from, to)) }
                }
                var points = [Snapshot.DailySummary?](repeating: nil, count: 7)
                for await (index, point) in group { points[index] = point }
                return points
            }
        }

        // Read a bounded number of pages. Never present a partial page as a total.
        func period(_ from: Date, _ to: Date) async throws -> Snapshot.Period? {
            guard from < to else { return Snapshot.Period.make([], from: from, to: to) }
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
        async let todaySummary = dailySummary(start, end)
        async let yesterdaySummary = dailySummary(earlier, priorEnd)
        async let history = earlierWeek()
        var current = try await period(start, end)
        var previous = try? await period(earlier, priorEnd)
        // The server summary covers the entire window independently of log pagination.
        let today = await todaySummary
        let yesterday = await yesterdaySummary
        current?.dailySummary = today
        previous?.dailySummary = yesterday
        if let cost = today?.cost { current?.estimatedCost = cost }
        if let cost = yesterday?.cost { previous?.estimatedCost = cost }
        var week = await history
        if week.indices.contains(todayIndex) {
            week[todayIndex] = current.map { period in
                let successCount = today?.successRate != nil ? today?.successCount : nil
                return .init(totalCount: today?.requests ?? period.requests,
                             successCount: successCount ?? (today?.requests == nil ? period.failures.map { period.requests - $0 } : nil),
                             failedCount: today?.failures ?? period.failures, totalCost: period.estimatedCost)
            }
        }
        let balance = try JSONDecoder().decode(Dashboard.self, from: await dashboard).totalBalance
        let siteBalances = (try? JSONDecoder().decode([Snapshot.SiteBalance].self, from: await sites))
            .map(Snapshot.SiteBalance.top)
        return Snapshot(generatedAt: formatter.string(from: end), walletBalance: balance,
                        current: current, previous: previous,
                        historyLimited: current?.requestSeries.isEmpty ?? true, walletHistory: nil,
                        siteBalances: siteBalances, dayStart: start, week: week)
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
                             siteBalances: snapshot.siteBalances, dayStart: snapshot.dayStart, week: snapshot.week)
        let data = try JSONEncoder().encode(saved)
        defaults.set(String(decoding: data, as: UTF8.self), forKey: "metapim.snapshot")
    }
}
