import Foundation

struct Snapshot: Codable {
    struct DailySummary: Codable, Sendable {
        let totalCount: Int?
        let successCount: Int?
        let failedCount: Int?
        let totalCost: Double?

        var requests: Int? { totalCount.flatMap { $0 >= 0 ? $0 : nil } }
        var failures: Int? { failedCount.flatMap { $0 >= 0 && $0 <= (requests ?? Int.max) ? $0 : nil } }
        var cost: Double? { totalCost.flatMap { $0.isFinite ? $0 : nil } }
        var successRate: Double? {
            guard let requests, let successCount, requests > 0, (0...requests).contains(successCount) else { return nil }
            return Double(successCount) / Double(requests)
        }
    }

    struct SiteBalance: Codable {
        let id: Int
        let name: String
        let totalBalance: Double?

        static func top(_ sites: [Self]) -> [Self] {
            Array(sites.sorted { lhs, rhs in
                switch (lhs.totalBalance, rhs.totalBalance) {
                case let (a?, b?) where a != b: return a > b
                case (_?, nil): return true
                case (nil, _?): return false
                default:
                    if lhs.name != rhs.name { return lhs.name < rhs.name }
                    return lhs.id < rhs.id
                }
            }.prefix(4))
        }
    }

    struct BalancePoint: Codable {
        let at: String
        let balance: Double
    }

    struct Period: Codable {
        let requests: Int
        let failures: Int?
        let cacheRate: Double?
        let averageLatency: Double?
        let input: Double?
        let output: Double?

        let requestSeries: [Int]
        let failureSeries: [Int]?
        let cacheSeries: [Double?]
        var estimatedCost: Double?
        let costSeries: [Double?]?
        var dailySummary: DailySummary? = nil

        var successRate: Double? {
            if let dailySummary, dailySummary.requests != nil { return dailySummary.successRate }
            guard requests > 0, let failures, (0...requests).contains(failures) else { return nil }
            return Double(requests - failures) / Double(requests)
        }

        static func countOnly(_ count: Int) -> Period {
            Period(requests: count, failures: nil, cacheRate: nil, averageLatency: nil,
                   input: nil, output: nil, requestSeries: [], failureSeries: nil, cacheSeries: [],
                   estimatedCost: nil, costSeries: nil)
        }

        static func make(_ logs: [Log], from: Date, to: Date) -> Period {
            let bucketCount = max(1, Int(ceil(to.timeIntervalSince(from) / 3600)))
            var requests = Array(repeating: 0, count: bucketCount)
            var failures = requests
            var inputs = Array(repeating: 0.0, count: bucketCount)
            var cache = inputs
            var costs = inputs
            var knownCosts = Array(repeating: true, count: requests.count)

            var latency: [Double] = [], outputs: [Double] = [], allInputs: [Double] = []
            var completeStatus = true
            for log in logs {
                guard let date = log.date, date >= from, date < to else { continue }
                let seconds = date.timeIntervalSince(from)
                let index = Int(seconds / 3600)
                requests[index] += 1
                if let cost = log.estimatedCost, cost.isFinite { costs[index] += cost }
                else { knownCosts[index] = false }
                if let status = log.status { if status != "success" { failures[index] += 1 } }
                else { completeStatus = false }
                if let value = log.latencyMs, value >= 0 { latency.append(value) }
                if let value = log.completionTokens, value >= 0 { outputs.append(value) }
                if let input = log.effectiveInput {
                    allInputs.append(input)
                    if let read = log.cacheReadTokens, read >= 0, input > 0 {
                        inputs[index] += input
                        cache[index] += min(read, input)
                    }
                }

            }
            let count = requests.reduce(0, +)
            let cacheDenominator = inputs.reduce(0, +)

            let failedCount: Int? = completeStatus ? failures.reduce(0, +) : nil
            let failureSeries: [Int]? = completeStatus ? failures : nil
            let cacheRate: Double? = cacheDenominator > 0 ? cache.reduce(0, +) / cacheDenominator : nil
            let averageLatency: Double? = latency.isEmpty ? nil : latency.reduce(0, +) / Double(latency.count)
            let inputTotal: Double? = allInputs.isEmpty && count > 0 ? nil : allInputs.reduce(0, +)
            let outputTotal: Double? = outputs.isEmpty && count > 0 ? nil : outputs.reduce(0, +)
            let cacheSeries: [Double?] = inputs.indices.map { index -> Double? in
                guard inputs[index] > 0 else { return nil }
                return cache[index] / inputs[index]
            }
            let costSeries: [Double?] = costs.indices.map { knownCosts[$0] ? costs[$0] : nil }
            let estimatedCost: Double? = knownCosts.contains(false) ? nil : costs.reduce(0, +)
            return Period(requests: count, failures: failedCount, cacheRate: cacheRate,
                          averageLatency: averageLatency, input: inputTotal, output: outputTotal,
                          requestSeries: requests,
                          failureSeries: failureSeries, cacheSeries: cacheSeries,
                          estimatedCost: estimatedCost, costSeries: costSeries)
        }
    }

    struct Log: Decodable {
        let id: Int
        let createdAt: String?
        let status: String?

        let latencyMs: Double?
        let promptTokens: Double?
        let completionTokens: Double?
        let cacheReadTokens: Double?
        let cacheCreationTokens: Double?
        let estimatedCost: Double?

        var date: Date? { createdAt.flatMap(Snapshot.parseDate) }
        var effectiveInput: Double? {
            if promptTokens == nil && cacheReadTokens == nil && cacheCreationTokens == nil { return nil }
            let prompt = max(0, promptTokens ?? 0)
            let cache = max(0, cacheReadTokens ?? 0) + max(0, cacheCreationTokens ?? 0)
            return cache > prompt ? prompt + cache : prompt
        }
    }

    let generatedAt: String
    let walletBalance: Double?
    let current: Period?
    let previous: Period?
    let historyLimited: Bool?
    let walletHistory: [BalancePoint]?
    let siteBalances: [SiteBalance]?
    var dayStart: Date? = nil
    var week: [DailySummary?]? = nil

    static func dayCalendar(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2
        return calendar
    }

    func isToday(at date: Date, timeZone: TimeZone = .autoupdatingCurrent) -> Bool {
        dayStart == Self.dayCalendar(in: timeZone).startOfDay(for: date)
    }

    static func updatedBalanceHistory(_ history: [BalancePoint]?, point: BalancePoint) -> [BalancePoint] {
        var points = history ?? []
        if points.last?.at.prefix(16) == point.at.prefix(16) { points.removeLast() }
        return Array((points + [point]).suffix(12))
    }

    static func parseDate(_ raw: String) -> Date? {
        let text = raw.replacingOccurrences(of: " ", with: "T")
        let value = text.count == 19 ? text + "Z" : text
        let hasFractionalSeconds = value.dropFirst(19).first == "."
        return try? Date.ISO8601FormatStyle(includingFractionalSeconds: hasFractionalSeconds).parse(value)
    }
}
