import AppKit
import SwiftUI
import LiveCore
import OSLog

@MainActor
enum MenuBarLabel {
    static let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    private static let numberWidth = ("999" as NSString).size(withAttributes: [.font: font]).width
    private static let textWidth = ceil(("999 t/s" as NSString).size(withAttributes: [.font: font]).width)
    static let length = textWidth + 14

    static func speedTitle(_ speed: String) -> NSAttributedString {
        let title = NSMutableAttributedString(string: " " + speed, attributes: [.font: font])
        // Fit wider readings such as 1.0K in the same three-digit field.
        // AppKit represents horizontal expansion as the log of the scale.
        if let number = speed.split(separator: " ").first {
            let range = NSRange(location: 1, length: number.utf16.count)
            let width = title.attributedSubstring(from: range).size().width
            if width > numberWidth {
                title.addAttribute(.expansion, value: log(numberWidth / width), range: range)
            }
        }
        // The status button centers its title. Pad the left to keep t/s fixed.
        title.addAttribute(.kern, value: textWidth - title.size().width, range: NSRange(location: 0, length: 1))
        return title
    }

    static func apply(speed: String?, badge: @autoclosure () -> String, to button: NSButton) {
        // The icon and font are fixed at setup. Compare before measuring or styling the title.
        let text = speed.map { " " + $0 } ?? badge()
        guard button.title != text else { return }
        let label = speed.map(speedTitle) ?? NSAttributedString(string: text, attributes: [.font: font])
        // Leave room for the status button's edge insets and icon spacing.
        let showLogo = speed == nil && label.size().width + (button.image?.size.width ?? 0) + 12 <= length
        let position: NSControl.ImagePosition = showLogo ? .imageLeading : .noImage
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            if button.imagePosition != position { button.imagePosition = position }
            button.attributedTitle = label
        }
        button.setAccessibilityLabel("oMLX Live，" + (speed.map { "解码速度 " + $0 } ?? text))
    }
}

/// Keep only the user's metric choice between presentations. A hidden hosting
/// controller would keep measuring the SwiftUI panel as the monitor changes.
@MainActor
final class MenuPopover: NSObject, NSPopoverDelegate {
    private let selection = MenuPanel.Selection()
    private(set) var current: NSPopover?

    func prepare(store: Monitor, open: @escaping () -> Void) -> NSPopover {
        if let current { return current }
        let panel = NSPopover()
        panel.behavior = .transient
        panel.animates = false
        panel.delegate = self
        let controller = NSHostingController(rootView: MenuPanel(store: store, selection: selection, open: open))
        controller.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
        panel.contentViewController = controller
        current = panel
        return panel
    }

    func popoverDidClose(_ notification: Notification) {
        if let panel = notification.object as? NSPopover { discard(panel) }
    }

    func discard(_ panel: NSPopover) {
        guard panel === current else { return }
        panel.delegate = nil
        (panel.contentViewController as? NSHostingController<MenuPanel>)?.sizingOptions = []
        panel.contentViewController = nil
        current = nil
    }
}

@MainActor
final class MenuBar: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: MenuBarLabel.length)
    private let popover = MenuPopover()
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
            button.font = MenuBarLabel.font
            button.toolTip = "oMLX Live · 点击查看详情"
            button.target = self
            button.action = #selector(toggle)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        store.updateBar = { [weak self] in self?.update() }
        update()
    }

    private func update() {
        guard let button = item.button else { return }
        MenuBarLabel.apply(speed: store.barDecode, badge: store.badge, to: button)
    }

    @objc private func showWindow() {
        popover.current?.performClose(nil)
        open()
    }

    @objc func toggle() {
        guard let button = item.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            popover.current?.performClose(nil)
            let menu = NSMenu()
            menu.addItem(withTitle: "打开监控窗口", action: #selector(showWindow), keyEquivalent: "o").target = self
            menu.addItem(withTitle: store.paused ? "恢复采集" : "暂停采集", action: #selector(pause), keyEquivalent: "p").target = self
            menu.addItem(withTitle: "重新连接", action: #selector(reconnect), keyEquivalent: "r").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "退出 oMLX Live", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            item.menu = menu
            button.performClick(nil)
            item.menu = nil
        } else if let panel = popover.current, panel.isShown {
            panel.performClose(nil)
        } else {
            guard button.window != nil else { return }
            let panel = popover.prepare(store: store) { [weak self] in self?.showWindow() }
            panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            log.notice("Status panel shown=\(panel.isShown, privacy: .public)")
            if panel.isShown {
                panel.contentViewController?.view.window?.makeKey()
            } else {
                // AppKit can decline to show when the status item isn't visible.
                popover.discard(panel)
            }
        }
    }

    @objc private func pause() { store.togglePause() }
    @objc private func reconnect() { store.connect() }
}
