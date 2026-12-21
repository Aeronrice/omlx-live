import Foundation

package enum Format {
    package static func number(_ n: Double?, _ digits: Int = 1) -> String {
        guard let n, n.isFinite else { return "—" }
        return String(format: "%.*f", digits, n)
    }

    package static func percent(_ fraction: Double?, _ digits: Int = 1) -> String {
        guard let fraction else { return "—" }
        return number(fraction * 100, digits) + "%"
    }

    package static func count(_ n: Int?) -> String {
        n?.formatted(.number.locale(Locale(identifier: "en_US"))) ?? "—"
    }

    package static func ms(_ value: Double?, _ digits: Int = 0) -> String {
        guard let value else { return "—" }
        return value >= 1000 ? number(value / 1000, 2) + " s" : number(value, digits) + " ms"
    }

    package static func memory(_ bytes: Double?, _ unit: Bool = true) -> String {
        guard let bytes else { return "—" }
        return number(bytes / 1_073_741_824) + (unit ? " GiB" : "")
    }

    package static func rate(_ value: Double?, metric: Metric, unit: Bool = true) -> String {
        guard let value else { return "—" }
        if metric == .draft { return percent(value) }
        return number(value) + (unit ? " tok/s" : "")
    }
}

package enum BarMode: String, Identifiable, CaseIterable, Sendable {
    case summary = "等级与速度"
    case tier = "实时等级"
    case decode = "解码速度"
    case prefill = "预填充速度"
    case draft = "草稿接受率"
    case memory = "引擎内存"
    case icon = "仅图标"

    package var id: Self { self }

    package func title(engine: Engine?, fallback: String) -> String {
        if self == .icon { return "" }
        guard let engine else { return fallback }
        if engine.unavailable { return "异常" }
        if engine.ready == false { return "加载中" }
        let tier = engine.liveGrade?.tier ?? "—"
        func speed(_ value: Double?) -> String? {
            guard let value else { return nil }
            if value >= 1000 { return Format.number(value / 1000) + "k t/s" }
            return Format.number(value, value < 10 ? 1 : 0) + " t/s"
        }

        let decode = speed(engine.decode?.windowTps)
        let prefill = speed(engine.prefill?.windowTps)
        switch self {
        case .summary:
            let activity: String
            if engine.prefilling && !engine.decoding {
                activity = prefill.map { "P " + $0 } ?? engine.state
            } else if let decode {
                activity = decode
            } else if let prefill, !engine.decoding {
                activity = "P " + prefill
            } else {
                activity = engine.state
            }
            return tier == "—" ? activity : tier + "  " + activity
        case .tier: return tier == "—" ? "待采样" : tier
        case .decode: return decode ?? engine.state
        case .prefill: return prefill ?? engine.state
        case .draft: return engine.draftAcceptance?.windowRate.map { Format.percent($0, 0) } ?? engine.state
        case .memory: return Format.memory(engine.memory?.currentBytes)
        case .icon: return ""
        }
    }
}
