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

    package static func decodeSpeed(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "— t/s" }
        if value >= 1000 { return number(value / 1000) + "K t/s" }
        // Keep the integer display within three digits until the K threshold.
        return number(min(value, 999), value < 10 ? 1 : 0) + " t/s"
    }
}
