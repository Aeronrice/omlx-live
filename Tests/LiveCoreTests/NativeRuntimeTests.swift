import SwiftUI
import Testing
import LiveCore
@testable import OMLXLive

private func snapshot(_ engines: String, at time: Int = 1) throws -> Snapshot {
    try Snapshot.read(Data("""
    {"timestamp":\(time),"omlx":{"ok":true,"loaded_models":[]},"engines":[\(engines)]}
    """.utf8))
}

private let loading = """
{"model":"Demo-8B-4bit","port":8000,"runtime":"omlx","ready":false,
 "native":{"engine_type":"batched","loading_elapsed_seconds":3.4,"loading_remaining_seconds_estimate":1.5},
 "memory":{"estimated_bytes":6442450944},"context_tokens":65536}
"""

private let idle = """
{"model":"Demo-Vision-32B-Instruct-Quantized","port":8000,"runtime":"omlx","ready":true,
 "native":{"engine_type":"vlm","activity_available":true},
 "requests":{"completed":8},"decode":{"output_tokens":2100,"tokens_per_second":99.2},
 "prefill":{"input_tokens":4000,"tokens_per_second":1850}}
"""

private func active(_ speed: Double) -> String {
    """
    {"model":"Demo-Vision-32B-Instruct-Quantized","pid":null,"port":8000,"runtime":"omlx","ready":true,
     "native":{"engine_type":"vlm","activity_available":true,"max_tokens":4096},
     "context_tokens":131072,"live_grade":{"tier":"S","basis":"实时","score":79.5},
     "decode":{"output_tokens":2100,"window_tps":\(speed),"tokens_per_second":99.2},
     "prefill":{"input_tokens":4000,"window_tps":2210.5,"tokens_per_second":1850},
     "memory":{"current_bytes":12500000000,"estimated_bytes":13000000000},
     "cache":{"token_hit_rate":0.6,"reused_tokens":6000,"prompt_tokens":10000},
     "requests":{"completed":8},"scheduler":{"active":2,"decoding":1,"prefilling":1,"queued":1},
     "active_requests":[{"phase":"decode","generated_tokens":624,"max_new_tokens":1024,
                         "tokens_per_second":\(speed),"age_ms":4092},
                        {"phase":"prefill","prompt_processed":1536,"prompt_tokens":8192,
                         "tokens_per_second":2210.5,"age_ms":735}]}
    """
}

@Test func nativeSelectionAndMissingActivity() throws {
    let splash = #"{"model":"Demo","port":8100,"pid":100,"ready":true,"runtime":"splash"}"#
    let mixed = try snapshot([splash, loading, active(132)].joined(separator: ","))
    #expect(Set(mixed.engines.map(\.id)).count == 3)
    let engine = try #require(mixed.select(nil))
    #expect(engine.isNative && engine.pid == nil)
    #expect(engine.state == "生成中" && engine.activeCount == 2)
    #expect(engine.metrics == [.decode, .prefill])
    #expect(engine.native?.maxTokens == 4096)
    #expect(engine.activeRequests?.first?.tokensPerSecond == 132)
    #expect(Metric.decode.reading(engine).basis == .live)
    #expect(Metric.prefill.reading(engine).basis == .live)
    #expect(Metric.decode.activeTokens(engine) == 624)
    #expect(Metric.prefill.activeTokens(engine) == 1536)
    #expect(mixed.select("100:8100")?.metrics == Metric.allCases)
    let second = try #require(mixed.select(mixed.engines[1].id))
    #expect(second.state == "加载中")
    #expect(second.loadingTime == "已用 3.4 秒 · 预计剩余 1.5 秒")
    #expect(second.memory?.currentBytes == nil && second.memory?.estimatedBytes == 6442450944)
    let restricted = try #require(snapshot("""
        {"model":"Demo","runtime":"omlx","port":8000,"ready":true,"native":{"activity_available":false}}
        """).select(nil))
    #expect(restricted.state == "活动不可用" && restricted.activeLabel == "—")
}

@MainActor
@Test func nativeViewsAndGradeRecap() throws {
    let suite = "OMLXLiveTests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = Monitor(directory: FileManager.default.temporaryDirectory.appendingPathComponent(suite), defaults: defaults)
    defer { store.stop() }
    store.handle(.frame(try snapshot(loading)))
    #expect(store.barDecode == nil && store.badge == "加载中")
    #expect(ImageRenderer(content: MenuPanel(store: store, open: {})).cgImage != nil)
    for n in 0...60 {
        let speed = 145 + 10 * sin(Double(n) / 3) + 8 * cos(Double(n) * 1.4)
        store.handle(.frame(try snapshot(active(speed), at: n)))
    }
    let engine = try #require(store.engine)
    #expect(store.barDecode == Format.decodeSpeed(engine.decode?.windowTps))
    #expect(store.history.series[engine.id]?.count == 61)
    let panel = MenuPanel(store: store, open: {}).environment(\.colorScheme, .dark)
        .background(Color(white: 0.11))
    let detail = EngineDetails(store: store, engine: engine)
        .frame(width: 648).padding(24).environment(\.colorScheme, .light).background(Color.white)
    let compact = try #require(ImageRenderer(content: panel).cgImage)
    let full = try #require(ImageRenderer(content: detail).cgImage)
    #expect(compact.width == 362 && compact.height < 500)
    #expect(full.width == 696 && full.height < 750)
    if let dest = ProcessInfo.processInfo.environment["OMLX_TEST_RENDER_DIR"] {
        let panelPNG = try #require(NSBitmapImageRep(cgImage: compact).representation(using: .png, properties: [:]))
        try panelPNG.write(to: URL(fileURLWithPath: dest).appendingPathComponent("native-panel.png"))
        let renderer = ImageRenderer(content: detail)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: dest).appendingPathComponent("native-detail.png"))
    }
    store.handle(.frame(try snapshot(idle, at: 61)))
    let quiet = try #require(store.engine)
    #expect(quiet.id == engine.id)
    #expect(store.barDecode == "— t/s" && store.badge == "空闲")
    #expect(Metric.decode.reading(quiet).value == nil && Metric.decode.cumulative(quiet) == 99.2)
    #expect(Metric.prefill.reading(quiet).value == nil && Metric.prefill.cumulative(quiet) == 1850)
    #expect(store.history.series[quiet.id]?.last?.values.isEmpty == true)
    store.handle(.frame(try snapshot(active(150), at: 62)))
    store.handle(.frame(try snapshot("", at: 63)))
    #expect(store.lastGrades.byTier == ["S": 2])
    #expect(store.badge == "待机" && store.history.series.isEmpty)
}
