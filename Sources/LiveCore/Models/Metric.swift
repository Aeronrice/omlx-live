import Foundation

package enum Metric: String, CaseIterable, Identifiable, Sendable {
    case decode = "Decode"
    case prefill = "Prefill"
    case draft = "Draft"
    package var id: Self { self }
    package var title: String {
        switch self {
        case .decode: "解码速度"
        case .prefill: "预填充速度"
        case .draft: "草稿接受率"
        }
    }

    package func window(_ engine: Engine) -> Double? {
        switch self {
        case .decode: engine.decode?.windowTps
        case .prefill: engine.prefill?.windowTps
        case .draft: engine.draftAcceptance?.windowRate
        }
    }

    package enum Basis: String {
        case live = "实时"
        case window = "近 5 秒"
        case cumulative = "累计"
        case missing = "待采样"
    }

    package func reading(_ engine: Engine) -> (value: Double?, basis: Basis) {
        if let value = window(engine) { return (value, engine.isNative ? .live : .window) }
        if !engine.isNative, self != .prefill, let value = cumulative(engine) { return (value, .cumulative) }
        return (nil, .missing)
    }

    package func cumulative(_ engine: Engine) -> Double? {
        switch self {
        case .decode: (engine.decode?.outputTokens ?? 0) > 0 ? engine.decode?.tokensPerSecond : nil
        case .prefill: (engine.prefill?.inputTokens ?? 0) > 0 ? engine.prefill?.tokensPerSecond : nil
        case .draft: (engine.draftAcceptance?.draftedTokens ?? 0) > 0 ? engine.draftAcceptance?.cumulativeRate : nil
        }
    }

    package func batch(_ engine: Engine) -> Double? {
        switch self {
        case .decode: engine.decode?.batchSpeed
        case .prefill: engine.prefill?.batchSpeed
        case .draft: engine.draftAcceptance?.lastBatch?.rate
        }
    }

    package func activeTokens(_ engine: Engine) -> Int? {
        guard self != .draft, let requests = engine.activeRequests else { return nil }
        let rows = requests.filter { $0.phase == (self == .decode ? "decode" : "prefill") }
        guard !rows.isEmpty else { return nil }
        var total = 0
        for row in rows {
            guard let tokens = self == .decode ? row.generatedTokens : row.promptProcessed,
                  tokens >= 0, tokens <= Int.max - total else { return nil }
            total += tokens
        }
        return total
    }
}

package struct Sample: Sendable {
    package let time: Double
    package let values: [Metric: Double]
}

package struct History: Sendable {
    package private(set) var series: [String: [Sample]] = [:]
    private var totals: [String: [Int]] = [:]
    package init() {}

    package mutating func record(_ frame: Snapshot) {
        let alive = Set(frame.engines.map(\.id))
        series = series.filter { alive.contains($0.key) }
        totals = totals.filter { alive.contains($0.key) }
        for e in frame.engines where !e.unavailable {
            let counts = [e.decode?.outputTokens ?? 0, e.prefill?.inputTokens ?? 0, e.draftAcceptance?.draftedTokens ?? 0]
            var points = series[e.id] ?? []
            if !e.isNative || e.requests?.completed != nil {
                if let old = totals[e.id], zip(counts, old).contains(where: { $0 < $1 }) {
                    points = []
                }
                totals[e.id] = counts
            }
            points.removeAll { $0.time < frame.timestamp - 60 || $0.time >= frame.timestamp }
            var values: [Metric: Double] = [:]
            for metric in Metric.allCases { values[metric] = metric.window(e) }
            points.append(Sample(time: frame.timestamp, values: values))
            series[e.id] = Array(points.suffix(128))
        }
    }
}
