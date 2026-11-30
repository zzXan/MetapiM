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
        precondition(full.current?.estimatedCost == 1.234567 && full.previous?.estimatedCost == 0.5)
        precondition(full.current?.requestSeries.reduce(0, +) == 2751)
        precondition(full.current?.requestSeries.count == 19 && full.current?.requestSeries.last == 2750)
        precondition(full.dayStart == Snapshot.parseDate("2026-11-26T16:00:00Z"))
        precondition(full.weekStart == Snapshot.parseDate("2026-11-22T16:00:00Z"))
        precondition(full.weekRequests == 4000 && full.priorWeekRequests == 3000)
        precondition(full.siteBalances?.map(\.name) == ["Alpha", "Beta", "Gamma", "Delta"])
        precondition(full.siteBalances?.map(\.totalBalance) == [8.25, 0, -0.5, nil])
        let cached = try JSONEncoder().encode(full)
        let restored = try JSONDecoder().decode(Snapshot.self, from: cached)
        let localZone = TimeZone(secondsFromGMT: 8 * 3600)!
        precondition(restored.isToday(at: now, timeZone: localZone))
        precondition(restored.isThisWeek(at: now, timeZone: localZone) && restored.weekRequests == 4000)
        precondition(!restored.isThisWeek(at: Snapshot.parseDate("2026-11-29T16:00:00Z")!, timeZone: localZone))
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
        print("PASS: 2,751-call pagination, exact balance and aggregates, incomplete data, previous-window failure, no redirects")
    }
}
