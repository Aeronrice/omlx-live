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
    package let startsSegment: Bool
}

/// A pin follows a model across a unique runtime restart. Samples belong to one process only.
package struct EngineSelection: Equatable, Sendable {
    package let id: String
    package let model: String
    private let isNative: Bool

    package init(_ engine: Engine) {
        id = engine.id
        model = engine.model
        isNative = engine.isNative
    }

    package func resolved(in frame: Snapshot) -> Self? {
        let matches = frame.engines.filter { $0.model == model && $0.isNative == isNative }
        if matches.contains(where: { $0.id == id }) { return self }
        if matches.count == 1, let replacement = matches.first { return Self(replacement) }
        // An offline server or a loaded model without a readable engine is inconclusive.
        if !frame.omlx.ok || !matches.isEmpty || frame.omlx.loadedModels?.contains(model) != false { return self }
        return nil
    }
}

package struct History: Sendable {
    private struct Track: Sendable {
        let engine: EngineSelection
        var totals: [Int]?
        var gap = false
    }

    private var tracks: [String: Track] = [:]
    private var samples: [String: [Sample]] = [:]
    private var interrupted = false
    package var series: [String: [Sample]] { interrupted ? [:] : samples }
    package init() {}

    /// Hide the last frame until the collector reports again.
    package mutating func interrupt() { interrupted = true }

    package mutating func record(_ frame: Snapshot) {
        let active = Set(frame.engines.lazy.filter { !$0.unavailable }.map(\.id))
        let window = (frame.timestamp - 60)..<frame.timestamp
        for (id, track) in tracks where !active.contains(id) {
            if track.engine.resolved(in: frame) == track.engine {
                samples[id]?.removeAll { !window.contains($0.time) }
                if samples[id]?.isEmpty == false {
                    tracks[id]?.gap = true
                    continue
                }
            }
            tracks[id] = nil
            samples[id] = nil
        }
        for e in frame.engines where !e.unavailable {
            let key = EngineSelection(e)
            var track = tracks[key.id] ?? Track(engine: key)
            var points = samples.removeValue(forKey: key.id) ?? []
            if track.engine != key {
                track = Track(engine: key)
                points = []
            }
            let counts = [e.decode?.outputTokens ?? 0, e.prefill?.inputTokens ?? 0, e.draftAcceptance?.draftedTokens ?? 0]
            if !e.isNative || e.requests?.completed != nil {
                if let old = track.totals, zip(counts, old).contains(where: { $0 < $1 }) {
                    points = []
                }
                track.totals = counts
            }
            points.removeAll { !window.contains($0.time) }
            var values: [Metric: Double] = [:]
            for metric in e.metrics { values[metric] = metric.window(e) }
            points.append(Sample(time: frame.timestamp, values: values, startsSegment: interrupted || track.gap))
            if points.count > 128 { points.removeFirst(points.count - 128) }
            track.gap = false
            tracks[key.id] = track
            samples[key.id] = points
        }
        interrupted = false
    }
}
