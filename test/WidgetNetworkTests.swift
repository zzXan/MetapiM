import Foundation

@main
struct WidgetNetworkTests {
    static func main() async throws {
        let root = CommandLine.arguments[1]
        let token = "fixture-only"
        let now = Snapshot.parseDate("2026-11-27T11:00:00Z")!
        func fetch(_ mode: String) async throws -> Snapshot {
            try await WidgetNetwork.fetch(WidgetSession(server: "\(root)/\(mode)", token: token), now: now,
                                          timeZone: TimeZone(secondsFromGMT: 8 * 3600)!)
        }
        let full = try await fetch("full")
        precondition(full.walletBalance == 128.5)
        precondition(full.current?.requests == 2751 && full.current?.failures == 23)
        precondition(full.current?.successRate == 0.95)
        precondition(full.recentDays?.map { $0?.requests } == [120, 121, 100, 0, nil, 100, 2800])
        precondition(full.recentDays?.map { $0?.failures } == [30, 31, 10, 0, nil, 10, 140])
        precondition(full.recentDays?[0]?.successRate == 0.75 && full.recentDays?[3]?.successRate == nil)
        precondition(full.recentDays?.map { $0?.cost } == [1.234567, 1.234567, 1.234567, 0, nil, 0.9, 1.234567])
        precondition(full.current?.estimatedCost == 1.234567 && full.previous?.estimatedCost == 0.5)
        precondition(full.current?.requestSeries.reduce(0, +) == 2751)
        precondition(full.current?.requestSeries.count == 19 && full.current?.requestSeries.last == 2750)
        precondition(full.dayStart == Snapshot.parseDate("2026-11-26T16:00:00Z"))
        precondition(full.siteBalances?.map(\.name) == ["Alpha", "Beta", "Gamma", "Delta"])
        precondition(full.siteBalances?.map(\.totalBalance) == [8.25, 0, -0.5, nil])
        let cached = try JSONEncoder().encode(full)
        let restored = try JSONDecoder().decode(Snapshot.self, from: cached)
        precondition(restored.recentDays?.count == 7 && restored.recentDays?[6]?.requests == 2800)
        var oldCache = try JSONSerialization.jsonObject(with: cached) as! [String: Any]
        oldCache["week"] = oldCache.removeValue(forKey: "recentDays")
        let oldCacheData = try JSONSerialization.data(withJSONObject: oldCache)
        let upgraded = try JSONDecoder().decode(Snapshot.self, from: oldCacheData)
        precondition(upgraded.recentDays == nil && upgraded.current?.requests == full.current?.requests)
        let localZone = TimeZone(secondsFromGMT: 8 * 3600)!
        precondition(restored.isToday(at: now, timeZone: localZone))
        precondition(!restored.isToday(at: Snapshot.parseDate("2026-11-27T16:00:00Z")!, timeZone: localZone))
        precondition(!String(decoding: cached, as: UTF8.self).contains("fixture-secret"))
        precondition(full.current?.cacheRate == 0.9 && full.current?.output == 5502)
        precondition(full.previous?.requests == 1 && full.historyLimited != true)
        let capped = try await fetch("capped")
        precondition(capped.current?.requests == 12001 && capped.current?.failures == nil && capped.historyLimited == true)
        precondition(capped.current?.estimatedCost == 1.234567)
        precondition(capped.siteBalances?.isEmpty == true)
        let inconsistent = try await fetch("inconsistent")
        precondition(inconsistent.current?.requestSeries.isEmpty == true && inconsistent.historyLimited == true)
        precondition(inconsistent.current?.estimatedCost == 1.234567)
        let zeroCost = try await fetch("zero-cost")
        precondition(zeroCost.current?.estimatedCost == 0)
        let previousFailed = try await fetch("previous-failed")
        precondition(previousFailed.walletBalance == 128.5 && previousFailed.previous == nil)
        precondition(previousFailed.siteBalances == nil)
        let legacy = try await fetch("legacy")
        precondition(legacy.current?.estimatedCost == 2.75 && legacy.current?.requests == 2751)
        do {
            _ = try await fetch("redirect")
            fatalError("redirect unexpectedly succeeded")
        } catch let error as URLError where error.code == .badServerResponse { }
        print("PASS: rolling seven days, same-clock comparison, 2,751-call pagination, balance, incomplete data, no redirects")
    }
}
