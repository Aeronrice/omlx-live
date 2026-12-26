import SwiftUI
import Testing
import LiveCore
@testable import OMLXLive

@MainActor
@Test func menuSpeedKeepsUnitAlignedAcrossDigitChanges() {
    let button = NSButton(frame: NSRect(x: 0, y: 0, width: MenuBarLabel.length, height: 24))
    button.image = LiveLogo.menuIcon()
    let reference = ceil(("999 t/s" as NSString).size(withAttributes: [.font: MenuBarLabel.font]).width)
    #expect(MenuBarLabel.length == reference + 14)
    let values: [Double?] = [nil, 4.2, 9.99, 10, 60, 99.4, 99.6, 101, 999, 999.9, 1000, 999, 1250, 99_900, 99]
    for value in values {
        let speed = Format.decodeSpeed(value)
        MenuBarLabel.apply(speed: speed, badge: "生成中", to: button)
        let title = button.attributedTitle
        #expect(button.imagePosition == .noImage)
        #expect(title.string.trimmingCharacters(in: .whitespaces) == speed)
        #expect(abs(title.size().width - reference) < 0.01)
        #expect(title.attribute(.expansion, at: title.length - 1, effectiveRange: nil) == nil)
    }
    for badge in ["待机", "加载中", "认证失败", "离线"] {
        MenuBarLabel.apply(speed: nil, badge: badge, to: button)
        #expect(button.title == badge)
        #expect(button.frame.width == MenuBarLabel.length)
        #expect(button.imagePosition == (badge.count == 2 ? .imageLeading : .noImage))
    }
}

@MainActor
@Test func prefillStopsOnFirstQuietPoll() throws {
    let store = Monitor(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    defer { store.stop() }
    func update(_ time: Int, prefilling: Int, decoding: Int, rate: Int? = nil) throws -> Engine {
        let data = Data("""
        {"timestamp":\(time),"omlx":{"ok":true},"engines":[{
        "pid":1,"port":8001,"model":"Synthetic","ready":true,
        "scheduler":{"prefilling":\(prefilling),"decoding":\(decoding)},
        "prefill":{"input_tokens":400,"window_tps":\(rate.map(String.init) ?? "null"),"tokens_per_second":1500,
                   "current":{"valid":true,"tokens_per_second":1300}},
        "decode":{"output_tokens":200,"tokens_per_second":120},
        "draft_acceptance":{"drafted_tokens":100,"cumulative_rate":0.4}}]}
        """.utf8)
        store.handle(.frame(try Snapshot.read(data)))
        return try #require(store.engine)
    }

    let active = try update(1, prefilling: 1, decoding: 0, rate: 2000)
    #expect(Metric.prefill.reading(active).value == 2000)
    #expect(Metric.prefill.reading(active).basis == .window)
    #expect(store.barDecode == "— t/s")
    let decoding = try update(2, prefilling: 0, decoding: 1)
    #expect(Metric.prefill.reading(decoding).value == nil)
    #expect(Metric.prefill.reading(decoding).basis == .missing)
    #expect(Metric.decode.reading(decoding).basis == .cumulative)
    #expect(Metric.decode.reading(decoding).value == 120)
    #expect(Metric.draft.reading(decoding).basis == .cumulative)
    #expect(Metric.draft.reading(decoding).value == 0.4)
    #expect(store.barDecode == "— t/s")
    let idle = try update(3, prefilling: 0, decoding: 0)
    #expect(store.badge == "空闲")
    #expect(Metric.prefill.reading(idle).value == nil)
    #expect(Metric.prefill.reading(idle).basis == .missing)
    #expect(Metric.prefill.cumulative(idle) == 1500)
    #expect(Metric.prefill.batch(idle) == 1300)
    let points = try #require(store.history.series[idle.id])
    #expect(points.map { $0.values[.prefill] } == [2000, nil, nil])
    #expect(ImageRenderer(content: MenuPanel(store: store, open: {})).cgImage != nil)
    #expect(ImageRenderer(content: Dashboard(store: store).frame(width: 780, height: 668)).cgImage != nil)
}

@MainActor
@Test func syntheticDashboard() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = Monitor(directory: folder)
    for n in 0...60 {
        let speed = 119 + 11 * sin(Double(n)/4) - 12 * sin(Double(n)/2.3) + 6 * cos(Double(n)*2.1)
        let data = Data("""
        {"timestamp":\(n),"omlx":{"ok":true},"engines":[{
        "pid":101,"port":8002,"model":"Demo-32B-Quantized-4bit","draft_model":"Demo-32B-Draft","ready":true,"context_tokens":131072,
        "live_grade":{"tier":"S","basis":"窗口","score":80.1},
        "decode":{"tokens_per_second":101.1,"output_tokens":100,"window_tps":\(speed),"tok_per_cycle":4.2,
        "current":{"valid":true,"tokens_per_second":120.4}},
        "prefill":{"input_tokens":2000,"window_tps":2458.4,"tokens_per_second":1234.5},
        "draft_acceptance":{"drafted_tokens":100,"accepted_tokens":38,"window_rate":0.45,"cumulative_rate":0.38,
        "last_batch":{"valid":true,"drafted_tokens":5,"accepted_draft_tokens":2}},
        "memory":{"current_bytes":12000000000,"limit_bytes":32000000000,"peak_bytes":14300000000},
        "ttft_ms":{"samples":1,"p50":420.0,"p95":700.9},"itl_ms":{"samples":2,"p50":7.8},
        "requests":{"completed":35,"submitted":36,"failed":0},
        "cache":{"token_hit_rate":0.834,"reused_tokens":8340,"prompt_tokens":10000},
        "scheduler":{"prefilling":0,"decoding":1,"queued":0},"active_requests":[{"phase":"decode","generated_tokens":350,"age_ms":4032}]}]}
        """.utf8)
        store.handle(.frame(try Snapshot.read(data)))
    }
    let engine = try #require(store.engine)
    #expect(store.history.series[engine.id]?.count == 61)
    #expect(store.badge == "生成中")
    #expect(store.barDecode == "122 t/s")
    #expect(store.online)
    let summary = MenuPanel(store: store, open: {}).environment(\.colorScheme, .light)
        .background(Color.white)
    let detail = EngineDetails(store: store, engine: engine)
        .frame(width: 732).padding(24).environment(\.colorScheme, .light).background(Color.white)
    let compact = try #require(ImageRenderer(content: summary).cgImage)
    let full = try #require(ImageRenderer(content: detail).cgImage)
    #expect(compact.width == 362 && compact.height < 500)
    #expect(full.width == 780 && full.height < 750)
    if let dest = ProcessInfo.processInfo.environment["OMLX_TEST_RENDER_DIR"] {
        let panelPNG = try #require(NSBitmapImageRep(cgImage: compact).representation(using: .png, properties: [:]))
        try panelPNG.write(to: URL(fileURLWithPath: dest).appendingPathComponent("splash-panel.png"))
        let sample = ImageRenderer(content: detail)
        sample.scale = 2
        let rendered = try #require(sample.cgImage)
        do {
            let png = NSBitmapImageRep(cgImage: rendered).representation(using: .png, properties: [:])
            try png?.write(to: URL(fileURLWithPath: dest).appendingPathComponent("monitor.png"))
        }
    }
    store.handle(.failed("模拟中断"))
    #expect(store.engine == nil && store.badge == "采集异常" && store.history.series.isEmpty)
    #expect(ImageRenderer(content: MenuPanel(store: store, open: {})).cgImage != nil)
    #expect(ImageRenderer(content: Dashboard(store: store).frame(width: 780, height: 668)).cgImage != nil)
    store.stop()
}
