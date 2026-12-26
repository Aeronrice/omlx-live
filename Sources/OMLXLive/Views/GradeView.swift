import SwiftUI
import LiveCore

struct GradeView: View {
    let grade: Engine.Grade?
    var compact = false
    var native = false
    @State private var showing = false
    var color: Color {
        switch grade?.tier {
        case "S+": .purple
        case "S": .mintInk
        case "A": .blue
        case "B": .orange
        case "C": .red
        default: .secondary
        }
    }
    var body: some View {
        Button { showing.toggle() } label: {
            HStack(spacing: 8) {
                Text(grade?.tier ?? "—")
                    .font(.system(size: compact ? 19 : 25, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
                    .frame(width: compact ? 38 : 46, height: compact ? 38 : 46)
                    .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: compact ? 11 : 13))
                if !compact {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(grade?.score.map { Format.number($0) + " 分" } ?? "待采样")
                            .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                        Text("实时等级").font(.caption).foregroundStyle(.secondary)
                    }.frame(minWidth: 52)
                }
            }
        }.buttonStyle(.plain).help("查看等级评分明细")
        .popover(isPresented: $showing) {
            let rules = GradeRules.shared
            VStack(alignment: .leading, spacing: 11) {
                Text("实时评分  ·  " + (native ? "oMLX Runtime" : (grade?.basis ?? "待采样"))).font(.headline)
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                    GridRow { Text("指标"); Text("基础权重"); Text("得分") }.foregroundStyle(.secondary)
                    ForEach(native ? rules.omlx : rules.splash, id: \.name) { item in
                        GridRow {
                            Text(item.name)
                            Text("\(item.weight)%")
                            Text(Format.number(grade?.components?[item.name.lowercased()]))
                        }
                    }
                }.monospacedDigit()
                Divider()
                Text(rules.thresholdLabel).font(.caption)
                Text("近 \(rules.windowSeconds) 秒内连续预填充至少 \(rules.prefillMinimum) 个 token 时，Prefill 才计分。缺失项不计分，其余权重按比例调整。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(18).frame(width: 268)
        }
    }
}
