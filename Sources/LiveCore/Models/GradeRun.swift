import Foundation

/// SwiftPM embeds the same immutable rules that ship beside the Python collector.
package struct GradeRules: Decodable, Sendable {
    package struct Tier: Decodable, Sendable {
        package let name: String
        package let minimum: Int
    }
    package struct Component: Decodable, Sendable {
        package let name: String
        package let weight: Int
    }
    package let tiers: [Tier]
    package let splash, omlx: [Component]
    package let prefillMinimum, windowSeconds: Int
    package static let shared = try! JSONDecoder().decode(Self.self, from: Data(PackageResources.GradeRules_json))

    package var thresholdLabel: String {
        tiers.enumerated().map { index, tier in
            if tier.minimum == 0, index > 0 { return "\(tier.name) < \(tiers[index - 1].minimum)" }
            return "\(tier.name) ≥ \(tier.minimum)"
        }.joined(separator: "    ")
    }
}

/// Only the five counts survive a completed run. The order also defines the chart rows.
package struct GradeCounts: Equatable, Sendable {
    package static let tiers = GradeRules.shared.tiers.map(\.name)
    package private(set) var byTier: [String: Int]

    package init(_ values: [String: Int] = [:]) {
        byTier = values.filter { Self.tiers.contains($0.key) && $0.value > 0 && $0.value <= Int.max / Self.tiers.count }
    }

    package var total: Int { byTier.values.reduce(0, +) }
    package subscript(tier: String) -> Int { byTier[tier, default: 0] }

    fileprivate mutating func record(_ tier: String) {
        byTier[tier, default: 0] += 1
    }
}

/// Count entries into a grade, independent of how often the UI redraws.
package struct GradeRun: Sendable {
    private var counts = GradeCounts()
    private var previousTier: String?
    private var previous: (id: String, input: Int, output: Int)?

    package init() {}

    package mutating func observe(_ engine: Engine) {
        guard !engine.unavailable, engine.ready != false, engine.native?.activityAvailable != false else { return }
        // Session totals can lag an oMLX request or be unavailable independently of live activity.
        let input = engine.isNative ? 0 : engine.prefill?.inputTokens ?? 0
        let output = engine.isNative ? 0 : engine.decode?.outputTokens ?? 0
        // Short requests can finish between polls. A lingering window or cumulative
        // score alone is not evidence of new work on an idle engine.
        let progressed: Bool
        if let previous, previous.id == engine.id, input >= previous.input, output >= previous.output {
            progressed = input > previous.input || output > previous.output
        } else {
            previousTier = nil
            progressed = false
        }
        previous = (engine.id, input, output)
        guard engine.activeCount > 0 || progressed else {
            previousTier = nil
            return
        }
        guard let grade = engine.liveGrade, grade.score != nil,
              GradeCounts.tiers.contains(grade.tier), grade.tier != previousTier else { return }
        counts.record(grade.tier)
        previousTier = grade.tier
    }

    package mutating func finish() -> GradeCounts? {
        defer { self = GradeRun() }
        return counts.total > 0 ? counts : nil
    }
}
