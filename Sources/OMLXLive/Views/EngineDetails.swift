import SwiftUI
import LiveCore

struct EngineDetails: View {
    let store: Monitor
    let engine: Engine
    @State private var selected: Metric = .decode

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 14) {
                GradeView(grade: engine.liveGrade)
                Divider().frame(height: 37)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(engine.model).font(.system(size: 16, weight: .semibold))
                            .lineLimit(1).truncationMode(.middle).help(engine.model)
                        Text(engine.state).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.mintInk)
                    }
                    Text("Draft   " + (engine.draftModel ?? "未配置"))
                        .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        .help(engine.draftModel ?? "未配置")
                }
                Spacer()
                EnginePicker(store: store)
            }
            Rates(engine: engine, selection: $selected)
            Trend(metric: selected, samples: store.history.series[engine.id] ?? [], interval: store.interval)
                .padding(13).surface()
            HStack(alignment: .top, spacing: 18) {
                VStack(spacing: 8) {
                    section("请求", symbol: "arrow.left.arrow.right")
                    item("进行中 / 排队", "\(engine.activeCount) / " + Format.count(engine.scheduler?.queued))
                    item("完成 / 提交", Format.count(engine.requests?.completed) + " / " + Format.count(engine.requests?.submitted))
                    item("预填充 / 解码", Format.count(engine.scheduler?.prefilling) + " / " + Format.count(engine.scheduler?.decoding))
                    item("失败", Format.count(engine.requests?.failed))
                }
                Divider()
                VStack(spacing: 8) {
                    section("延迟与草稿", symbol: "timer")
                    item("TTFT p50", Format.ms(engine.ttftMs?.median))
                    item("TTFT p95", Format.ms(engine.ttftMs?.p95))
                    item("ITL p50", Format.ms(engine.itlMs?.median, 1))
                    item("每步输出 AL", Format.number(engine.decode?.windowTokPerCycle ?? engine.decode?.tokPerCycle, 2))
                }
                Divider()
                VStack(spacing: 8) {
                    section("资源", symbol: "memorychip")
                    item("内存", Format.memory(engine.memory?.currentBytes, false) + " / " + Format.memory(engine.memory?.limitBytes))
                    item("峰值内存", Format.memory(engine.memory?.peakBytes))
                    item("缓存命中", Format.percent(engine.cache?.tokenHitRate))
                    item("上下文", Format.count(engine.contextTokens))
                }
            }.fixedSize(horizontal: false, vertical: true)
            if let requests = engine.activeRequests, !requests.isEmpty {
                Divider()
                ForEach(Array(requests.enumerated()), id: \.offset) { i, r in
                    HStack {
                        Text("请求 \(i+1)").foregroundStyle(.secondary)
                        if r.phase == "prefill" {
                            Text("预填充  " + Format.count(r.promptProcessed) + " / " + Format.count(r.promptTokens) + " tokens")
                        } else {
                            Text("已生成  " + Format.count(r.generatedTokens) + " tokens")
                        }
                        Spacer()
                        Text(Format.ms(r.ageMs))
                    }.font(.system(size: 12)).monospacedDigit()
                }
            }
            Divider()
            HStack {
                Text("Splash · \(String(engine.port))")
                Spacer()
                Text("Draft 接受  " + Format.count(engine.draftAcceptance?.acceptedTokens) + " / " + Format.count(engine.draftAcceptance?.draftedTokens))
                Spacer()
                Text("复用 Token  " + Format.count(engine.cache?.reusedTokens) + " / " + Format.count(engine.cache?.promptTokens))
            }.font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
    }

    private func section(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func item(_ name: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            Text(name).foregroundStyle(.secondary)
            Spacer(minLength: 1)
            Text(value).monospacedDigit()
        }.font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.77)
    }
}
