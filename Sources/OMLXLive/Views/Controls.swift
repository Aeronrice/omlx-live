import SwiftUI
import LiveCore

struct IconAction: View {
    let name: String
    let help: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
                .background(.primary.opacity(hover ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct OptionsMenu: View {
    @Bindable var store: Monitor
    var body: some View {
        Menu {
            Picker("刷新间隔", selection: $store.interval) {
                ForEach(1...3, id: \.self) { n in Text("每 \(n) 秒").tag(n) }
            }
            Divider()
            Button("重新连接", systemImage: "arrow.clockwise") { store.connect() }
            Button("退出 oMLX Live", systemImage: "power") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image(systemName: "gearshape").font(.system(size: 15)).frame(width: 28, height: 28)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.secondary)
        .help("刷新间隔与监控设置")
        .accessibilityLabel("监控设置")
    }
}

struct EnginePicker: View {
    @Bindable var store: Monitor
    var body: some View {
        let missing = store.engine == nil ? store.selection : nil
        if let engines = store.frame?.engines, engines.count > 1 || (missing != nil && !engines.isEmpty) {
            Menu {
                Picker("选择引擎", selection: $store.pinned) {
                    Text("自动跟随活跃引擎").tag(String?.none)
                    Divider()
                    if let missing {
                        Text(missing.model).tag(Optional(missing.id)).disabled(true)
                    }
                    ForEach(engines) { engine in
                        Text("\(engine.runtimeName) · \(engine.model) · \(String(engine.port))").tag(Optional(engine.id))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(store.pinned == nil ? "自动" : "已固定", systemImage: "cpu")
            }
            .fixedSize()
        }
    }
}

struct Connectivity: View {
    let store: Monitor
    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(store.online ? Color.mintInk : (store.paused ? .orange : .secondary))
                .frame(width: 7, height: 7)
            Text(store.online ? "oMLX 在线" : "oMLX " + store.badge)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}

extension View {
    func surface(_ corner: CGFloat = 15) -> some View {
        background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(.primary.opacity(0.09)))
    }
}
