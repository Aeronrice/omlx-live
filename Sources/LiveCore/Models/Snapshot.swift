import Foundation

// Only consume metrics from the CLI. Request IDs, raw errors and paths are never persisted.
package struct Snapshot: Decodable, Sendable {
    package let timestamp: Double
    package let pollInterval: Int?
    package let omlx: Server
    package let engines: [Engine]

    package var waitingForModel: Bool {
        omlx.ok && engines.isEmpty && omlx.loadedModels?.isEmpty == true
    }

    package static func read(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Self.self, from: data)
    }

    package struct Server: Decodable, Sendable, Equatable {
        package let ok: Bool
        package let loadedModels: [String]?
        private let error: String?
        package var authFailed: Bool { error?.contains("401") == true || error?.contains("403") == true }
    }

    package func select(_ pinned: String?) -> Engine? {
        if let pinned, let match = engines.first(where: { $0.id == pinned }) { return match }
        return engines.max { $0.priority < $1.priority }
    }
}

package struct Engine: Decodable, Sendable, Identifiable {
    package let model: String
    package let draftModel: String?
    package let pid: Int?
    package let port: Int
    package let runtime: String?
    package let native: Native?
    package let ready: Bool?
    package let contextTokens: Int?
    private let error: String?
    package let liveGrade: Grade?
    package let draftAcceptance: Acceptance?
    package let decode, prefill: Throughput?
    package let ttftMs, itlMs: Latency?
    package let requests: Requests?
    package let scheduler: Scheduler?
    package let activeRequests: [ActiveRequest]?
    package let cache: Cache?
    package let memory: Memory?

    package var isNative: Bool { runtime == "omlx" }
    package var runtimeName: String { isNative ? "oMLX" : "Splash" }
    package var id: String {
        if !isNative, let pid { return "\(pid):\(port)" }
        return "\(runtimeName):\(port):\(model)"
    }
    package var metrics: [Metric] { isNative ? [.decode, .prefill] : Metric.allCases }
    package var loadingTime: String? {
        guard ready == false, let elapsed = native?.loadingElapsedSeconds else { return nil }
        var label = "已用 " + Format.number(elapsed) + " 秒"
        if let remaining = native?.loadingRemainingSecondsEstimate {
            label += " · 预计剩余 " + Format.number(remaining) + " 秒"
        }
        return label
    }
    package var unavailable: Bool { error != nil }
    package var decoding: Bool { (scheduler?.decoding ?? 0) > 0 || activeRequests?.contains { $0.phase == "decode" } == true }
    package var prefilling: Bool { (scheduler?.prefilling ?? 0) > 0 || activeRequests?.contains { $0.phase == "prefill" } == true }
    package var activeCount: Int {
        max(scheduler?.active ?? 0, activeRequests?.count ?? 0, (scheduler?.decoding ?? 0) + (scheduler?.prefilling ?? 0))
    }
    package var activeLabel: String { native?.activityAvailable == false ? "—" : Format.count(activeCount) }
    package var state: String {
        if unavailable { return "读取失败" }
        if ready == false { return "加载中" }
        if native?.activityAvailable == false { return "活动不可用" }
        if decoding { return "生成中" }
        if prefilling { return "预填充" }
        if activeCount > 0 { return "处理中" }
        if (scheduler?.queued ?? 0) > 0 { return "排队中" }
        return "空闲"
    }

    fileprivate var priority: Int {
        if unavailable { return -1 }
        if ready == false { return isNative ? 2 : 0 }
        if decoding { return 5 }
        if prefilling { return 4 }
        if activeCount > 0 || (scheduler?.queued ?? 0) > 0 { return 3 }
        if decode?.windowTps != nil || prefill?.windowTps != nil { return 2 }
        return 1
    }

    package struct Native: Decodable, Sendable {
        package let engineType: String?
        package let maxTokens: Int?
        package let loadingElapsedSeconds, loadingRemainingSecondsEstimate: Double?
        package let activityAvailable: Bool?
    }
    package struct Grade: Decodable, Sendable {
        package let tier: String
        package let score: Double?
        package let basis: String?
        package let components: [String: Double]?
    }
    package struct Acceptance: Decodable, Sendable {
        package let cumulativeRate, windowRate: Double?
        package let draftedTokens, acceptedTokens, windowDrafted, windowAccepted: Int?
        package let lastBatch: Batch?
    }
    package struct Batch: Decodable, Sendable {
        package let valid: Bool?
        package let tokensPerSecond, wallMs: Double?
        package let draftedTokens, acceptedDraftTokens, inputTokens: Int?
        package var rate: Double? {
            guard valid == true, let acceptedDraftTokens, let draftedTokens, draftedTokens > 0 else { return nil }
            return Double(acceptedDraftTokens) / Double(draftedTokens)
        }
    }
    package struct Throughput: Decodable, Sendable {
        package let tokensPerSecond, windowTps, tokPerCycle, windowTokPerCycle, draftedPerCycle: Double?
        package let inputTokens, outputTokens: Int?
        package let current: Batch?
        package var batchSpeed: Double? { current?.valid == true ? current?.tokensPerSecond : nil }
    }
    package struct Latency: Decodable, Sendable {
        package let samples: Int?
        package let p50, p95: Double?
        package var median: Double? { (samples ?? 1) > 0 ? p50 : nil }
    }
    package struct Requests: Decodable, Sendable {
        package let submitted, completed, failed: Int?
    }
    package struct Scheduler: Decodable, Sendable {
        package let active, prefilling, decoding, queued, waitingResources: Int?
    }
    package struct ActiveRequest: Decodable, Sendable {
        package let phase: String?
        package let generatedTokens, promptProcessed, promptTokens, maxNewTokens: Int?
        package let ageMs, tokensPerSecond: Double?
    }
    package struct Cache: Decodable, Sendable {
        package let tokenHitRate: Double?
        package let reusedTokens, promptTokens: Int?
    }
    package struct Memory: Decodable, Sendable {
        package let currentBytes, estimatedBytes, limitBytes, peakBytes: Double?
    }
}
