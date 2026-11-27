import Foundation

struct Snapshot: Codable {
    struct Distribution: Codable {
        let name: String
        let count: Int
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
        let distribution: [Distribution]
        let requestSeries: [Int]
        let failureSeries: [Int]?
        let cacheSeries: [Double?]

        static func countOnly(_ count: Int) -> Period {
            Period(requests: count, failures: nil, cacheRate: nil, averageLatency: nil,
                   input: nil, output: nil, distribution: [], requestSeries: [], failureSeries: nil, cacheSeries: [])
        }

        static func make(_ logs: [Log], from: Date) -> Period {
            var requests = Array(repeating: 0, count: 12)
            var failures = requests
            var inputs = Array(repeating: 0.0, count: 12)
            var cache = inputs
            var keys: [String: Int] = [:]
            var latency: [Double] = [], outputs: [Double] = [], allInputs: [Double] = []
            var completeStatus = true
            for log in logs {
                guard let date = log.date else { continue }
                let seconds = date.timeIntervalSince(from)
                guard seconds >= 0 && seconds < 3600 else { continue }
                let index = Int(seconds / 300)
                requests[index] += 1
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
                let key = log.downstreamKeyName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                keys[key.isEmpty ? "未标记" : key, default: 0] += 1
            }
            let count = requests.reduce(0, +)
            let cacheDenominator = inputs.reduce(0, +)
            var distribution: [Distribution] = []
            for (name, count) in keys {
                distribution.append(Distribution(name: name, count: count))
            }
            distribution.sort { lhs, rhs in
                if lhs.count == rhs.count { return lhs.name < rhs.name }
                return lhs.count > rhs.count
            }
            let topKeys: [Distribution] = Array(distribution.prefix(3))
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
            return Period(requests: count, failures: failedCount, cacheRate: cacheRate,
                          averageLatency: averageLatency, input: inputTotal, output: outputTotal,
                          distribution: topKeys, requestSeries: requests,
                          failureSeries: failureSeries, cacheSeries: cacheSeries)
        }
    }

    struct Log: Decodable {
        let id: Int
        let createdAt: String?
        let status: String?
        let downstreamKeyName: String?
        let latencyMs: Double?
        let promptTokens: Double?
        let completionTokens: Double?
        let cacheReadTokens: Double?
        let cacheCreationTokens: Double?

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
