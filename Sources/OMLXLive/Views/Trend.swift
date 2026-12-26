import SwiftUI
import LiveCore

struct RatesAndTrend: View {
    let store: Monitor
    let engine: Engine
    @Binding var selection: Metric
    var compact = false

    var body: some View {
        Rates(engine: engine, selection: $selection, compact: compact)
        let trend = Trend(metric: selection, samples: store.history.series[engine.id] ?? [],
                          interval: store.interval, compact: compact)
        if compact {
            trend
        } else {
            trend.padding(13).surface()
        }
    }
}

private struct Trend: View {
    let metric: Metric
    let samples: [Sample]
    let interval: Int
    var compact = false

    var body: some View {
        let values = samples.compactMap { $0.values[metric] }
        let peak = values.max() ?? 0
        let ceiling = metric == .draft ? 1 : max(1, peak * 1.1)
        VStack(spacing: 9) {
            if !compact {
                HStack {
                    Text(metric.title).font(.headline)
                    Text("最近 60 秒").foregroundStyle(.secondary).font(.caption)
                    Spacer()
                    if !values.isEmpty {
                        Text("峰值  " + Format.rate(peak, metric: metric))
                            .monospacedDigit().foregroundStyle(.secondary).font(.caption)
                    }
                }
            }
            Canvas { context, size in
                for i in 0...2 {
                    let y = size.height / 2 * CGFloat(i)
                    var grid = Path()
                    grid.move(to: CGPoint(x: 0, y: y))
                    grid.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(grid, with: .color(.secondary.opacity(0.2)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 4]))
                }
                guard let last = samples.last else { return }
                var segment: [CGPoint] = []
                func plot(_ points: [CGPoint], into ctx: inout GraphicsContext) {
                    guard let start = points.first, let end = points.last else { return }
                    var line = Path()
                    line.move(to: start)
                    for p in points.dropFirst() { line.addLine(to: p) }
                    var area = line
                    area.addLine(to: CGPoint(x: end.x, y: size.height))
                    area.addLine(to: CGPoint(x: start.x, y: size.height))
                    area.closeSubpath()
                    ctx.fill(area, with: .linearGradient(Gradient(colors: [metric.tint.opacity(0.23), metric.tint.opacity(0.015)]),
                        startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                    ctx.stroke(line, with: .color(metric.tint), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    ctx.fill(Path(ellipseIn: CGRect(x: end.x-2.5, y: end.y-2.5, width: 5, height: 5)), with: .color(metric.tint))
                }
                var previous = 0.0
                for sample in samples {
                    if sample.startsSegment || sample.values[metric] == nil || sample.time - previous > Double(interval) + 1.5 {
                        plot(segment, into: &context)
                        segment = []
                    }
                    if let value = sample.values[metric] {
                        let x = size.width * (1 - (last.time - sample.time) / 60)
                        let y = size.height * (1 - min(max(value / ceiling, 0), 1))
                        segment.append(CGPoint(x: x, y: y))
                    }
                    previous = sample.time
                }
                plot(segment, into: &context)
            }
            .frame(height: compact ? 42 : 72)
            .overlay {
                if values.isEmpty {
                    Text("等待" + metric.title + "采样")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())
                }
            }
            .accessibilityLabel(metric.title + "近一分钟趋势")
            if !compact {
                HStack {
                    Text("60 秒前")
                    Spacer()
                    Text("30 秒前")
                    Spacer()
                    Text("现在")
                }.font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
        }
    }
}

private struct Rates: View {
    let engine: Engine
    @Binding var selection: Metric
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 5 : 12) {
            ForEach(engine.metrics) { metric in
                let selected = selection == metric
                let reading = metric.reading(engine)
                Button { selection = metric } label: {
                    VStack(alignment: .leading, spacing: compact ? 5 : 8) {
                        HStack(spacing: 5) {
                            Circle().fill(metric.tint).frame(width: 6, height: 6)
                            Text(metric.rawValue).font(.system(size: compact ? 11 : 13, weight: .medium))
                            if !compact { Text(metric.title).foregroundStyle(.secondary).font(.caption) }
                            if compact && engine.isNative {
                                Spacer()
                                Text("实时 · t/s").font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(Format.rate(reading.value, metric: metric, unit: false))
                                .font(.system(size: compact ? 18 : 25, weight: .semibold, design: .rounded))
                                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                            if !compact && metric != .draft { Text("tok/s").font(.caption).foregroundStyle(.secondary) }
                        }
                        if engine.isNative {
                            HStack {
                                Text("会话均速")
                                Spacer()
                                Text(Format.rate(metric.cumulative(engine), metric: metric, unit: false))
                            }.font(.system(size: compact ? 10 : 12)).foregroundStyle(.secondary)
                            if !compact {
                                HStack {
                                    Text(metric == .decode ? "当前请求已生成 Token" : "当前请求已预填充 Token")
                                    Spacer()
                                    Text(Format.count(metric.activeTokens(engine)))
                                }
                            }
                        } else if compact {
                            Text(reading.basis.rawValue + (metric == .draft ? "" : " · t/s")).font(.system(size: 10)).foregroundStyle(.secondary)
                        } else {
                            HStack {
                                Text(reading.basis == .cumulative ? "近 5 秒" : "累计")
                                Spacer()
                                Text(Format.rate(reading.basis == .cumulative ? nil : metric.cumulative(engine), metric: metric, unit: false))
                            }
                            HStack {
                                Text("最近批次")
                                Spacer()
                                Text(Format.rate(metric.batch(engine), metric: metric, unit: false))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .font(.system(size: 12)).monospacedDigit()
                    .padding(compact ? 9 : 14)
                    .background(selected ? metric.tint.opacity(0.07) : Color.primary.opacity(0.022), in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? metric.tint.opacity(0.65) : .primary.opacity(0.07))
                    }
                    .overlay(alignment: .topTrailing) {
                        if !compact {
                            Text(reading.basis.rawValue)
                                .font(.system(size: 10.5)).foregroundStyle(.secondary)
                                .padding(14)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("查看" + metric.title + "趋势")
            }
        }
        .onChange(of: engine.isNative, initial: true) {
            if !engine.metrics.contains(selection) { selection = .decode }
        }
    }
}
