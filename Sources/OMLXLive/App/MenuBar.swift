import AppKit
import SwiftUI
import LiveCore
import OSLog

@MainActor
final class MenuBar: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel = NSPopover()
    private let store: Monitor
    private let open: () -> Void
    private let log = Logger(subsystem: "io.github.aeronrice.omlx-live", category: "MenuBar")
    var visible: Bool { item.isVisible && item.button != nil }

    init(store: Monitor, open: @escaping () -> Void) {
        self.store = store
        self.open = open
        super.init()
        item.autosaveName = "oMLXLive.Status"
        if let button = item.button {
            button.image = LiveLogo.menuIcon()
            button.imageScaling = .scaleProportionallyDown
            button.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            button.target = self
            button.action = #selector(toggle)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        panel.behavior = .transient
        panel.animates = false
        let controller = NSHostingController(rootView: MenuPanel(store: store) { [weak self] in self?.showWindow() })
        controller.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
        panel.contentViewController = controller
        store.updateBar = { [weak self] in self?.update() }
        update()
    }

    private func update() {
        guard let button = item.button else { return }
        let title = store.barTitle
        if button.title != title {
            button.title = title
            button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        }
        if title.isEmpty { button.imagePosition = .imageOnly }
        button.toolTip = store.tooltip
        button.setAccessibilityLabel("oMLX Live，" + (title.isEmpty ? store.badge : title))
    }

    @objc private func showWindow() {
        panel.performClose(nil)
        open()
    }

    @objc func toggle() {
        guard let button = item.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            panel.performClose(nil)
            let menu = NSMenu()
            menu.addItem(withTitle: "打开监控窗口", action: #selector(showWindow), keyEquivalent: "o").target = self
            menu.addItem(withTitle: store.paused ? "恢复采集" : "暂停采集", action: #selector(pause), keyEquivalent: "p").target = self
            menu.addItem(withTitle: "重新连接", action: #selector(reconnect), keyEquivalent: "r").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "退出 oMLX Live", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            item.menu = menu
            button.performClick(nil)
            item.menu = nil
        } else if panel.isShown {
            panel.performClose(nil)
        } else {
            panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            panel.contentViewController?.view.window?.makeKey()
            log.notice("Status panel shown=\(self.panel.isShown, privacy: .public)")
        }
    }

    @objc private func pause() { store.togglePause() }
    @objc private func reconnect() { store.connect() }
}
