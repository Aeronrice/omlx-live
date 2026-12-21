import AppKit
import SwiftUI
import OSLog

/// AppKit owns the persistent status item and the Dock transition when closing
/// the last window. Both surfaces host SwiftUI with one shared monitor.
@main
@MainActor
final class OMLXLiveApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let store = Monitor()
    private var menuBar: MenuBar?
    private var window: NSWindow?
    private var quitting = false
    private var closedAt: ContinuousClock.Instant?
    private let log = Logger(subsystem: "io.github.aeronrice.omlx-live", category: "Window")

    static func main() {
        let application = NSApplication.shared
        let delegate = OMLXLiveApp()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let bundleID = Bundle.main.bundleIdentifier,
           let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && $0.isFinishedLaunching }),
           let url = running.bundleURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            NSApp.terminate(nil)
            return
        }
        createMenu()
        menuBar = MenuBar(store: store) { [weak self] in self?.showWindow() }
        store.connect()
        showWindow()
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 780, height: 668),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "oMLX Live"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        let host = NSHostingView(rootView: Dashboard(store: store).ignoresSafeArea())
        host.sizingOptions = [.minSize]
        window.contentView = host
        window.minSize = .init(width: 696, height: 478)
        window.center()
        window.setFrameAutosaveName("oMLXLive.Monitor")
        return window
    }

    @objc private func showWindow() {
        closedAt = nil
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if window == nil { window = makeWindow() }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        log.notice("Monitor presented")
    }

    func windowWillClose(_ notification: Notification) {
        guard !quitting else { return }
        closedAt = .now
        window = nil
        // Let AppKit finish ordering the window out before removing the Dock icon.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window == nil, !self.quitting else { return }
            let changed = NSApp.setActivationPolicy(.accessory)
            self.log.notice("Monitor closed, accessory=\(changed, privacy: .public), statusItem=\(self.menuBar?.visible == true, privacy: .public)")
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // A second activation event can arrive during the transition out of the Dock.
        if let closedAt, closedAt.duration(to: .now) < .milliseconds(300) { return false }
        log.notice("Reopen requested")
        showWindow()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        quitting = true
        store.stop()
    }

    @objc private func refresh() { store.connect() }
    @objc private func togglePanel() { menuBar?.toggle() }
    @objc private func togglePause() { store.togglePause() }

    private func createMenu() {
        let menu = NSMenu()
        let app = NSMenu(title: "oMLX Live")
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = app
        app.addItem(withTitle: "关于 oMLX Live", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "隐藏 oMLX Live", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "退出 oMLX Live", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let monitor = NSMenu(title: "监控")
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = monitor
        monitor.addItem(withTitle: "打开监控窗口", action: #selector(showWindow), keyEquivalent: "o").target = self
        monitor.addItem(withTitle: "显示菜单栏面板", action: #selector(togglePanel), keyEquivalent: "l").target = self
        monitor.addItem(withTitle: "重新连接", action: #selector(refresh), keyEquivalent: "r").target = self
        monitor.addItem(withTitle: "暂停或恢复采集", action: #selector(togglePause), keyEquivalent: "p").target = self
        monitor.addItem(.separator())
        monitor.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        monitor.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        NSApp.mainMenu = menu
    }
}
