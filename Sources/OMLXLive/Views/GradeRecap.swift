import SwiftUI
import LiveCore

struct GradeRecap: View {
    let counts: GradeCounts
    let compact: Bool
    private let mint = Color(red: 0.28, green: 1, blue: 0.86)
    private var slots: Int { compact ? 24 : 32 }
    private var unit: Int { max(1, ((counts.byTier.values.max() ?? 0) + slots - 1) / slots) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 13 : 17, style: .continuous)
        Group {
            if compact {
                VStack(spacing: 0) {
                    heading.frame(height: 49)
                    rule.frame(height: 1)
                    chart.padding(.top, 11).padding(.bottom, 14)
                }
                .padding(.horizontal, 15)
            } else {
                HStack(spacing: 22) {
                    heading.frame(width: 190)
                    LinearGradient(colors: [.clear, .cyan.opacity(0.34), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(width: 1)
                    chart
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24).padding(.vertical, 19)
            }
        }
        .background {
            LinearGradient(colors: [Color(red: 0.026, green: 0.093, blue: 0.15),
                                    Color(red: 0.052, green: 0.058, blue: 0.13),
                                    Color(red: 0.11, green: 0.064, blue: 0.18)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(alignment: .topTrailing) {
                    RadialGradient(colors: [.indigo.opacity(0.28), .clear], center: .topTrailing,
                                   startRadius: 0, endRadius: compact ? 150 : 220)
                }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(LinearGradient(colors: [mint.opacity(0.44), .blue.opacity(0.15), .purple.opacity(0.55)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
    }

    private var rule: LinearGradient {
        LinearGradient(colors: [mint.opacity(0.45), .cyan.opacity(0.14), .purple.opacity(0.43)],
                       startPoint: .leading, endPoint: .trailing)
    }

    private var heading: some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 15))
        return layout {
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(0..<3) { index in
                        Rectangle().fill(mint.opacity(1 - Double(index) * 0.32)).frame(width: 3, height: 12)
                    }
                }
                .rotationEffect(.degrees(18)).shadow(color: mint.opacity(0.45), radius: 4)
                .accessibilityHidden(true)
                Text("等待模型加载")
                    .font(.system(size: compact ? 16 : 21, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .fixedSize()
            }
            Ribbon(neon: true)
                .frame(height: compact ? 42 : 76)
                .mask(LinearGradient(colors: [.clear, .white, .white, .white, .clear],
                                     startPoint: .leading, endPoint: .trailing))
                .shadow(color: .cyan.opacity(0.35), radius: 5)
                .accessibilityHidden(true)
        }
    }

    private var chart: some View {
        VStack(spacing: compact ? 5 : 7) {
            HStack(spacing: 6) {
                Text("上一轮等级触发").foregroundStyle(.white.opacity(0.92))
                if counts.total > 0 {
                    Text(Format.count(counts.total) + " 次").foregroundStyle(mint).monospacedDigit()
                }
                Spacer(minLength: 4)
                Text(counts.total > 0 ? "每点 \(Format.count(unit)) 次" : "暂无记录")
                    .font(.system(size: compact ? 10.5 : 12))
                    .foregroundStyle(Color(red: 0.68, green: 0.74, blue: 0.88))
            }
            .font(.system(size: compact ? 12 : 14, weight: .medium))
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.bottom, 4)
            ForEach(GradeCounts.tiers, id: \.self) { tier in
                let count = counts[tier]
                let color = neon(tier)
                HStack(spacing: 7) {
                    Text(tier).foregroundStyle(color).frame(width: 21, alignment: .leading)
                    dots(count: count, color: color)
                    Text(counts.total == 0 ? "—" : Format.count(count))
                        .foregroundStyle(.white.opacity(count > 0 ? 0.96 : 0.54))
                        .lineLimit(1).minimumScaleFactor(0.68)
                        .frame(width: compact ? 38 : 58, alignment: .trailing)
                }
                .font(.system(size: compact ? 12.5 : 14, weight: .semibold, design: .monospaced))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tier + (counts.total > 0 ? " 等级，\(count) 次" : " 等级，暂无记录"))
            }
        }
        .help("首次评级、等级变化或空闲后再次评级时计一次。连续相同等级只计一次。")
    }

    private func dots(count: Int, color: Color) -> some View {
        let unit = unit
        let slots = slots
        return Canvas { context, size in
            let step = size.width / CGFloat(slots)
            let radius = min(step * 0.32, compact ? 3.1 : 3.6)
            for index in 0..<slots {
                let center = CGPoint(x: (CGFloat(index) + 0.5) * step, y: size.height / 2)
                func dot(_ r: CGFloat) -> Path {
                    Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
                }
                let fraction = min(1, max(0, CGFloat(count - index * unit) / CGFloat(unit)))
                context.fill(dot(radius * 0.84), with: .color(color.opacity(0.17)))
                guard fraction > 0 else { continue }
                context.fill(dot(radius * 2.4), with: .radialGradient(Gradient(colors: [color.opacity(0.56), .clear]),
                                                                     center: center, startRadius: 0, endRadius: radius * 2.4))
                context.fill(dot(radius * sqrt(fraction)), with: .color(color))
            }
        }
        .frame(height: compact ? 15 : 17)
    }

    private func neon(_ tier: String) -> Color {
        switch tier {
        case "S+": Color(red: 0.91, green: 0.45, blue: 1)
        case "S": mint
        case "A": Color(red: 0.33, green: 0.76, blue: 1)
        case "B": Color(red: 1, green: 0.75, blue: 0.3)
        default: Color(red: 1, green: 0.37, blue: 0.54)
        }
    }
}
