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

    static func apply(speed: String?, badge: String, to button: NSButton) {
        let label = speed.map(speedTitle) ?? NSAttributedString(string: badge, attributes: [.font: font])
        // Leave room for the status button's edge insets and icon spacing.
        let showLogo = speed == nil && label.size().width + (button.image?.size.width ?? 0) + 12 <= length
        let position: NSControl.ImagePosition = showLogo ? .imageLeading : .noImage
        guard button.imagePosition != position || button.title != label.string else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            if button.imagePosition != position { button.imagePosition = position }
            button.attributedTitle = label
        }
        button.setAccessibilityLabel("oMLX Live，" + (speed.map { "解码速度 " + $0 } ?? badge))
    }
}

@MainActor
final class MenuBar: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: MenuBarLabel.length)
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
            button.font = MenuBarLabel.font
            button.toolTip = "oMLX Live · 点击查看详情"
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
        MenuBarLabel.apply(speed: store.barDecode, badge: store.badge, to: button)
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
