import SwiftUI
import LiveCore

struct EngineDetails: View {
    let store: Monitor
    let engine: Engine
    @State private var selected: Metric = .decode

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 14) {
                GradeView(grade: engine.liveGrade, native: engine.isNative)
                Divider().frame(height: 37)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(engine.model).font(.system(size: 16, weight: .semibold))
                            .lineLimit(1).truncationMode(.middle).help(engine.model)
                        Text(engine.state).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.mintInk)
                    }
                    Text(subtitle)
                        .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        .help(subtitle)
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
                    item("进行中 / 排队", engine.activeLabel + " / " + Format.count(engine.scheduler?.queued))
                    item("预填充 / 解码", Format.count(engine.scheduler?.prefilling) + " / " + Format.count(engine.scheduler?.decoding))
                    if engine.isNative {
                        item("会话已完成", Format.count(engine.requests?.completed))
                        item("最大输出", Format.count(engine.native?.maxTokens))
                    } else {
                        item("完成 / 提交", Format.count(engine.requests?.completed) + " / " + Format.count(engine.requests?.submitted))
                        item("失败", Format.count(engine.requests?.failed))
                    }
                }
                Divider()
                VStack(spacing: 8) {
                    if engine.isNative {
                        section("会话 Token", symbol: "square.stack.3d.up")
                        item("输入", Format.count(engine.cache?.promptTokens))
                        item("缓存复用", Format.count(engine.cache?.reusedTokens))
                        item("实际预填充", Format.count(engine.prefill?.inputTokens))
                        item("输出", Format.count(engine.decode?.outputTokens))
                    } else {
                        section("延迟与草稿", symbol: "timer")
                        item("TTFT p50", Format.ms(engine.ttftMs?.median))
                        item("TTFT p95", Format.ms(engine.ttftMs?.p95))
                        item("ITL p50", Format.ms(engine.itlMs?.median, 1))
                        item("每步输出 AL", Format.number(engine.decode?.windowTokPerCycle ?? engine.decode?.tokPerCycle, 2))
                    }
                }
                Divider()
                VStack(spacing: 8) {
                    section("资源", symbol: "memorychip")
                    if engine.isNative {
                        item("模型内存", Format.memory(engine.memory?.currentBytes))
                        item("估算大小", Format.memory(engine.memory?.estimatedBytes))
                    } else {
                        item("内存", Format.memory(engine.memory?.currentBytes, false) + " / " + Format.memory(engine.memory?.limitBytes))
                        item("峰值内存", Format.memory(engine.memory?.peakBytes))
                    }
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
                            let limit = r.maxNewTokens.map { " / " + Format.count($0) } ?? ""
                            Text("已生成  " + Format.count(r.generatedTokens) + limit + " tokens")
                        }
                        Spacer()
                        if let speed = r.tokensPerSecond {
                            Text(Format.rate(speed, metric: r.phase == "prefill" ? .prefill : .decode))
                        }
                        Text(Format.ms(r.ageMs))
                    }.font(.system(size: 12)).monospacedDigit()
                }
            }
            Divider()
            HStack {
                Text("\(engine.runtimeName) · \(String(engine.port))")
                Spacer()
                if engine.isNative {
                    if engine.native?.activityAvailable == false {
                        Text("暂时无法读取活动数据，请检查 oMLX 本地管理接口权限。")
                    } else if engine.ready != false && engine.requests?.completed == nil {
                        Text("暂时无法读取该模型的会话统计。")
                    } else {
                        Text("会话统计仅含本次 oMLX 服务启动后该模型已完成的请求。")
                    }
                } else {
                    Text("Draft 接受  " + Format.count(engine.draftAcceptance?.acceptedTokens) + " / " + Format.count(engine.draftAcceptance?.draftedTokens))
                    Spacer()
                    Text("复用 Token  " + Format.count(engine.cache?.reusedTokens) + " / " + Format.count(engine.cache?.promptTokens))
                }
            }.font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
    }

    private var subtitle: String {
        if engine.isNative {
            return ["oMLX Runtime", engine.native?.engineType?.uppercased(), engine.loadingTime]
                .compactMap { $0 }.joined(separator: "   ·   ")
        }
        return "Splash   ·   Draft   " + (engine.draftModel ?? "未配置")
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
