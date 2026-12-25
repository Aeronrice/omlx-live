import SwiftUI
import LiveCore

struct Dashboard: View {
    let store: Monitor
    @State private var showUsage = false
    var body: some View {
        let live = store.engine.map { !$0.unavailable } ?? false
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
                    if let engine = store.engine, live, !showUsage || store.usage == nil {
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
            HStack(spacing: 6) {
                Image(systemName: "menubar.rectangle")
                Text("关闭窗口后仍在菜单栏运行")
                Spacer()
                if let frame = store.frame {
                    Text("每 \(store.interval) 秒刷新   ·   " + (store.engine?.isNative == true ? "oMLX 实时活动   ·   " : "5 秒窗口   ·   "))
                    Text(Date(timeIntervalSince1970: frame.timestamp), format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute().second())
                        .monospacedDigit()
                } else { Text(store.badge) }
            }
            .padding(.horizontal, 22).frame(height: 35)
            .foregroundStyle(.secondary).font(.system(size: 11.5))
        }
        .frame(minWidth: 696, minHeight: 478)
        .onChange(of: live) { _, _ in showUsage = false }
        .tint(.mintInk)
    }
}
