import SwiftUI
import LiveCore

extension Color {
    static let mintInk = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.26, green: 0.89, blue: 0.77, alpha: 1)
        : NSColor(srgbRed: 0.0, green: 0.49, blue: 0.42, alpha: 1)
    })
}
extension Metric {
    var tint: Color {
        switch self {
        case .decode: .mintInk
        case .prefill: .blue
        case .draft: .purple
        }
    }
}
