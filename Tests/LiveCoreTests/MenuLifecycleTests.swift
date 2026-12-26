import SwiftUI
import Testing
import LiveCore
@testable import OMLXLive

@MainActor
@Test func menuPopoverReleasesItsHostAndRestoresTheMetric() throws {
    let suite = "OMLXLiveTests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    let store = Monitor(directory: folder, defaults: defaults)
    let presenter = MenuPopover()
    store.handle(.frame(try Snapshot.read(Data("""
        {"timestamp":1,"omlx":{"ok":true},"engines":[
         {"model":"Demo","port":8000,"runtime":"omlx","ready":true,"decode":{"window_tps":60}}]}
        """.utf8))))
    #expect(presenter.current == nil)

    // Exercise the delegate without creating a status item or showing a window.
    let first = presenter.prepare(store: store, open: {})
    let host = try #require(first.contentViewController as? NSHostingController<MenuPanel>)
    #expect(first.behavior == .transient && !first.animates)
    #expect(host.sizingOptions.contains(.preferredContentSize))
    #expect(host.sizingOptions.contains(.intrinsicContentSize))
    host.rootView.selection.metric = .prefill
    let closed = Notification(name: NSPopover.didCloseNotification, object: first)
    presenter.popoverDidClose(closed)
    #expect(host.sizingOptions.isEmpty && first.contentViewController == nil)
    #expect(presenter.current == nil)

    let next = presenter.prepare(store: store, open: {})
    let reopened = try #require(next.contentViewController as? NSHostingController<MenuPanel>)
    #expect(reopened !== host && reopened.rootView.selection.metric == .prefill)
    presenter.popoverDidClose(closed)
    #expect(presenter.current === next)
    presenter.discard(next)
    #expect(presenter.current == nil && next.contentViewController == nil)
}

@MainActor
private final class MenuTestButton: NSButton {
    var imageReads = 0
    override var image: NSImage? {
        get {
            imageReads += 1
            return super.image
        }
        set { super.image = newValue }
    }
}

@MainActor
@Test func unchangedMenuTitleSkipsIconMeasurementsAndUnusedBadge() {
    let button = MenuTestButton(frame: NSRect(x: 0, y: 0, width: MenuBarLabel.length, height: 24))
    button.image = NSImage(size: NSSize(width: 16, height: 16))
    MenuBarLabel.apply(speed: nil, badge: "待机", to: button)
    let reads = button.imageReads
    MenuBarLabel.apply(speed: nil, badge: "待机", to: button)
    #expect(button.imageReads == reads)
    func unusedBadge() -> String {
        Issue.record("Speed labels do not need an engine badge")
        return "生成中"
    }
    MenuBarLabel.apply(speed: "120 t/s", badge: unusedBadge(), to: button)
    MenuBarLabel.apply(speed: "120 t/s", badge: unusedBadge(), to: button)
    #expect(button.title == " 120 t/s" && button.imagePosition == .noImage)
    MenuBarLabel.apply(speed: nil, badge: "待机", to: button)
    #expect(button.title == "待机" && button.imagePosition == .imageLeading)
}
