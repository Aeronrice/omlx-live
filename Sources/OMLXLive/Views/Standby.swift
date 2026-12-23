import SwiftUI
import LiveCore

struct Standby: View {
    let store: Monitor
    var compact = false
    var body: some View {
        if store.frame?.waitingForModel == true {
            GradeRecap(counts: store.lastGrades, compact: compact)
        } else {
            status
        }
    }

    private var status: some View {
        ZStack(alignment: .leading) {
            LinearGradient(colors: [Color.mintInk.opacity(0.075), .blue.opacity(0.04), .indigo.opacity(0.085)],
                           startPoint: .leading, endPoint: .trailing)
            Ribbon()
                .padding(.leading, compact ? 197 : 326)
                .opacity(compact ? 0.72 : 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: compact ? 6 : 9) {
                Text(store.message.title)
                    .font(.system(size: compact ? 17 : 24, weight: .semibold, design: .rounded))
                Text(store.message.detail)
                    .font(.system(size: compact ? 12 : 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(store.message.detail)
                    .frame(maxWidth: compact ? 176 : 312, alignment: .leading)
                if store.paused || (!store.online && (store.frame != nil || store.failure != nil)) {
                    Button(store.paused ? "恢复采集" : "重新连接") { store.connect() }
                        .controlSize(.small).padding(.top, 3)
                }
            }
            .padding(.horizontal, compact ? 14 : 23)
        }
        .frame(height: compact ? 112 : 136)
        .clipShape(RoundedRectangle(cornerRadius: compact ? 12 : 17, style: .continuous))
    }
}

/// Decorative contour motif, separate from the measured data.
struct Ribbon: View {
    var neon = false
    var body: some View {
        Canvas { context, size in
            let gradient = neon ? Gradient(colors: [.cyan.opacity(0), Color(red: 0.16, green: 1, blue: 0.9), .cyan,
                                                    Color(red: 0.54, green: 0.45, blue: 1), .pink]) : Gradient(stops: [
                .init(color: .mintInk.opacity(0), location: 0),
                .init(color: .mintInk.opacity(0.48), location: 0.30),
                .init(color: .blue.opacity(0.55), location: 0.66),
                .init(color: .indigo.opacity(0.3), location: 1)
            ])
            let lines = neon ? 13 : 30
            for index in 0..<lines {
                let k = CGFloat(index) / CGFloat(lines - 1)
                func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: size.width * x, y: size.height * y) }
                var path = Path()
                path.move(to: point(0, 0.61 - k * 0.14))
                path.addCurve(to: point(0.44, 0.4 + k * 0.24),
                              control1: point(0.21, 0.65 - k * 0.45), control2: point(0.25, 0.99 - k * 0.08))
                path.addCurve(to: point(0.79, 0.66 - k * 0.32),
                              control1: point(0.67 - k * 0.19, -0.4 + k * 0.93), control2: point(0.61 + k * 0.18, 1.22 - k * 0.12))
                path.addCurve(to: point(1.04, 0.44 + k * 0.35),
                              control1: point(0.86, 0.47 - k * 0.54), control2: point(0.92, 0.08 + k * 0.42))
                context.stroke(path, with: .linearGradient(gradient, startPoint: .zero, endPoint: point(1, 0)),
                               lineWidth: neon ? 0.68 : 0.85)
            }
        }
    }
}
