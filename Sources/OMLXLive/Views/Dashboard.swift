import SwiftUI
import LiveCore

struct Dashboard: View {
    let store: Monitor
    @State private var showUsage = false
    var body: some View {
        let engine = store.engine
        let live = engine?.unavailable == false
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("oMLX Live").font(.system(size: 15, weight: .semibold))
                Spacer()
                if live && store.usage != nil {
                    Button(showUsage ? "返回实时监控" : "累计用量") { showUsage.toggle() }
                        .controlSize(.small)
                }
                Connectivity(store: store)
                Divider().frame(height: 15)
                IconAction(name: store.paused ? "play.fill" : "pause", help: store.paused ? "恢复采集" : "暂停采集") { store.togglePause() }
                OptionsMenu(store: store)
            }.padding(.leading, 88).padding(.trailing, 17).frame(height: 36)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let engine, live, !showUsage || store.usage == nil {
                        EngineDetails(store: store, engine: engine)
                    } else {
                        if !live {
                            Standby(store: store)
                            EnginePicker(store: store)
                        }
                        if let usage = store.usage {
                            UsageView(usage: usage)
                        } else {
                            ContentUnavailableView("还没有用量记录", systemImage: "chart.bar.xaxis",
                                description: Text("oMLX 保存统计数据后，这里会显示累计用量。"))
                        }
                    }
                }.padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 20)
            }
            Divider()
            DashboardFooter(store: store, native: engine?.isNative == true)
        }
        .frame(minWidth: 696, minHeight: 478)
        .onChange(of: live) { _, _ in showUsage = false }
        .tint(.mintInk)
    }
}

/// Keep the per-sample clock independent of the rest of the dashboard.
private struct DashboardFooter: View {
    let store: Monitor
    let native: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "menubar.rectangle")
            Text("关闭窗口后仍在菜单栏运行")
            Spacer()
            if let update = store.lastUpdate {
                Text("每 \(store.effectiveInterval) 秒刷新   ·   " + (native ? "oMLX 实时活动   ·   " : "5 秒窗口   ·   "))
                Text(update, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute().second())
                    .monospacedDigit()
            } else { Text(store.badge) }
        }
        .padding(.horizontal, 22).frame(height: 35)
        .foregroundStyle(.secondary).font(.system(size: 11.5))
    }
}
