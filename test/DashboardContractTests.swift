import Foundation

@main
struct DashboardContractTests {
    static func main() async throws {
        let start = Snapshot.parseDate("2026-11-27 10:00:00")!
        let fixture = Data("""
        [
          {"id":1,"createdAt":"2026-11-27 10:00:00","status":"success","downstreamKeyName":"Xcode","latencyMs":200,"promptTokens":120,"completionTokens":5,"cacheReadTokens":20,"cacheCreationTokens":5,"estimatedCost":0.25},
          {"id":2,"createdAt":"2026-11-27T10:05:20Z","status":"success","downstreamKeyName":"Xcode","latencyMs":400,"promptTokens":3,"completionTokens":17,"cacheReadTokens":97,"cacheCreationTokens":0,"estimatedCost":0.125},
          {"id":3,"createdAt":"2026-11-27T10:59:59.250Z","status":"timeout","downstreamKeyName":"Moyuu","promptTokens":50,"estimatedCost":0},
          {"id":4,"createdAt":"2026-11-27T11:00:00Z","status":"success","estimatedCost":99}
        ]
        """.utf8)
        let logs = try JSONDecoder().decode([Snapshot.Log].self, from: fixture)
        let end = start.addingTimeInterval(3600)
        let current = Snapshot.Period.make(logs, from: start, to: end)
        precondition(current.requests == 3 && current.failures == 1)
        precondition(current.estimatedCost == 0.375 && current.costSeries == [0.375])
        let missingCosts = try JSONDecoder().decode([Snapshot.Log].self, from: Data("[{\"id\":5,\"createdAt\":\"2026-11-27T10:10:00Z\"}]".utf8))
        precondition(Snapshot.Period.make(Array(logs.prefix(2)) + missingCosts, from: start, to: end).estimatedCost == nil)
        precondition(current.input == 270 && current.output == 22 && current.averageLatency == 300)
        precondition(abs(current.cacheRate! - 117.0 / 220.0) < 0.0000001)

        precondition(current.requestSeries == [3])
        let wholeMorning = Snapshot.Period.make(logs, from: start.addingTimeInterval(-36000), to: end.addingTimeInterval(1))
        precondition(wholeMorning.requestSeries == Array(repeating: 0, count: 10) + [3, 1])
        precondition(wholeMorning.cacheSeries[9] == nil)
        let incomplete = Snapshot.Period.countOnly(2751)
        precondition(incomplete.requests == 2751 && incomplete.failures == nil && incomplete.requestSeries.isEmpty)
        let empty = Snapshot.Period.make([], from: start, to: start)
        precondition(empty.requestSeries == [0])
        precondition(empty.estimatedCost == 0 && incomplete.estimatedCost == nil)
        precondition(empty.requests == 0 && empty.cacheRate == nil && empty.output == 0)
        let snap = Snapshot(generatedAt: "2026-11-27T11:00:00Z", walletBalance: 12.34, current: current,
                            previous: nil, historyLimited: false,
                            walletHistory: [Snapshot.BalancePoint(at: "2026-11-27T10:55:00Z", balance: 12.50)], siteBalances: nil)
        let graphPoint = Snapshot.BalancePoint(at: "2026-11-27T11:00:00Z", balance: 12.34)
        let history = Snapshot.updatedBalanceHistory(snap.walletHistory, point: graphPoint)
        precondition(history.map(\.balance) == [12.50, 12.34])
        let replace = Snapshot.BalancePoint(at: "2026-11-27T11:00:20Z", balance: 9)
        precondition(Snapshot.updatedBalanceHistory(history, point: replace).map(\.balance) == [12.50, 9])
        let cached = try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(snap))
        precondition(cached.walletBalance == 12.34 && cached.current?.requests == 3 && cached.current?.estimatedCost == 0.375)
        precondition(!cached.isToday(at: end, timeZone: TimeZone(secondsFromGMT: 0)!))
        let calendar = Snapshot.dayCalendar(in: TimeZone(identifier: "America/New_York")!)
        for (date, hours) in [("2026-03-08T15:00:00Z", 23), ("2026-11-01T15:00:00Z", 25)] {
            let day = calendar.dateInterval(of: .day, for: Snapshot.parseDate(date)!)!
            precondition(Snapshot.Period.make([], from: day.start, to: day.end).requestSeries.count == hours)
        }
        print("PASS: wallet snapshot round-trip, history buckets, request windows, split cache, failed calls, totals, no-data and oversized periods")
    }
}
