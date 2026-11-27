import Foundation

@main
struct WidgetNetworkTests {
    static func main() async throws {
        let root = CommandLine.arguments[1]
        let token = "fixture-only"
        let now = Snapshot.parseDate("2026-11-27T11:00:00Z")!
        func fetch(_ mode: String) async throws -> Snapshot {
            try await WidgetNetwork.fetch(WidgetSession(server: "\(root)/\(mode)", token: token), now: now)
        }
        let full = try await fetch("full")
        precondition(full.walletBalance == 128.5)
        precondition(full.current?.requests == 2751 && full.current?.failures == 23)
        precondition(full.current?.requestSeries.reduce(0, +) == 2751)
        precondition(full.current?.distribution.first?.count == 1890)
        precondition(full.current?.cacheRate == 0.9 && full.current?.output == 5502)
        precondition(full.previous?.requests == 0 && full.historyLimited != true)
        let capped = try await fetch("capped")
        precondition(capped.current?.requests == 3001 && capped.current?.failures == nil && capped.historyLimited == true)
        let inconsistent = try await fetch("inconsistent")
        precondition(inconsistent.current?.requestSeries.isEmpty == true && inconsistent.historyLimited == true)
        let previousFailed = try await fetch("previous-failed")
        precondition(previousFailed.walletBalance == 128.5 && previousFailed.previous == nil)
        do {
            _ = try await fetch("redirect")
            fatalError("redirect unexpectedly succeeded")
        } catch let error as URLError where error.code == .badServerResponse { }
        print("PASS: 2,751-call pagination, exact balance and aggregates, incomplete data, previous-window failure, no redirects")
    }
}
