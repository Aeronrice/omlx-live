import SwiftUI
import LiveCore

struct MenuPanel: View {
    let store: Monitor
    let open: () -> Void
    @State private var selected: Metric = .decode

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 7) {
                Text("oMLX Live").font(.system(size: 14, weight: .semibold))
                Spacer()
                Connectivity(store: store)
                IconAction(name: store.paused ? "play.fill" : "pause", help: store.paused ? "恢复采集" : "暂停采集") { store.togglePause() }
                OptionsMenu(store: store)
            }
            if let engine = store.engine, !engine.unavailable {
                HStack(spacing: 10) {
                    GradeView(grade: engine.liveGrade, compact: true, native: engine.isNative)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(engine.runtimeName).font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.mintInk).padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Color.mintInk.opacity(0.1), in: RoundedRectangle(cornerRadius: 4)).fixedSize()
                            Text(engine.model).font(.system(size: 13, weight: .medium))
                                .lineLimit(1).truncationMode(.middle).help(engine.model)
                        }
                        HStack(spacing: 6) {
                            Text(engine.state).foregroundStyle(Color.mintInk)
                            if let score = engine.liveGrade?.score {
                                Text(Format.number(score) + " 分").foregroundStyle(.secondary)
                            }
                            if let loading = engine.loadingTime {
                                Text(loading).foregroundStyle(.secondary)
                            } else if engine.native?.activityAvailable != false {
                                Text("进行中 \(engine.activeLabel) · 排队 \(Format.count(engine.scheduler?.queued))").foregroundStyle(.secondary)
                            }
                        }.font(.caption).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                    EnginePicker(store: store)
                }
                Rates(engine: engine, selection: $selected, compact: true)
                Trend(metric: selected, samples: store.history.series[engine.id] ?? [], interval: store.interval, compact: true)
                HStack {
                    if engine.isNative {
                        Text("上下文  " + Format.count(engine.contextTokens))
                    } else {
                        Text("TTFT  " + Format.ms(engine.ttftMs?.median))
                    }
                    Spacer()
                    Text("缓存  " + Format.percent(engine.cache?.tokenHitRate))
                    Spacer()
                    if engine.isNative, engine.memory?.currentBytes == nil {
                        Text("估算  " + Format.memory(engine.memory?.estimatedBytes))
                    } else {
                        Text("内存  " + Format.memory(engine.memory?.currentBytes))
                    }
                }.font(.system(size: 11.5)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
            } else {
                Standby(store: store, compact: true)
                EnginePicker(store: store)
                if let usage = store.usage {
                    Text("累计用量").font(.system(size: 12, weight: .medium))
                    UsageNumbers(usage: usage, compact: true).padding(.bottom, 3)
                }
            }
            Divider()
            HStack {
                Button(action: open) {
                    Label("打开监控窗口", systemImage: "macwindow")
                        .frame(height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain).keyboardShortcut("o")
                Spacer()
                IconAction(name: "power", help: "退出 oMLX Live") { NSApp.terminate(nil) }
            }
        }
        .padding(.horizontal, 17).padding(.top, 12).padding(.bottom, 13)
        .frame(width: 362)
        .fixedSize(horizontal: true, vertical: true)
        .tint(.mintInk)
    }
}
