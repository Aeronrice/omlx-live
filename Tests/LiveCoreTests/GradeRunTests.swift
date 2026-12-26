import SwiftUI
import Testing
import LiveCore
@testable import OMLXLive

@Test func sharedGradingRulesMatchTheDisplayedScale() {
    let rules = GradeRules.shared
    #expect(rules.thresholdLabel == "S+ ≥ 88    S ≥ 74    A ≥ 58    B ≥ 40    C < 40")
    #expect(GradeCounts.tiers == ["S+", "S", "A", "B", "C"])
    #expect(rules.omlx.map(\.weight) == [50, 50])
    #expect(rules.splash.map(\.weight) == [20, 35, 35, 10])
    #expect(rules.windowSeconds == 5 && rules.prefillMinimum == 128)
}

private func gradeFrame(_ tier: String? = nil, active: Bool = true, tokens: Int = 100,
                        online: Bool = true, loaded: Bool = false) throws -> Snapshot {
    let engine = tier.map { tier in
        """
        {"model":"Synthetic","pid":1,"port":8001,"ready":true,
         "live_grade":{"tier":"\(tier)","score":\(tier == "—" ? "null" : "90")},
         "scheduler":{"decoding":\(active ? 1 : 0)},
         "decode":{"output_tokens":\(tokens),"window_tps":548.2}}
        """
    } ?? ""
    return try Snapshot.read(Data("""
        {"timestamp":\(tokens),"omlx":{"ok":\(online),"loaded_models":\(loaded ? #"["Synthetic"]"# : "[]")},
         "engines":[\(engine)]}
        """.utf8))
}

@Test @MainActor func lastGradeRunOnlyClosesOnStandby() throws {
    let suite = "OMLXLiveTests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("等级与速度", forKey: "barMode")
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    let store = Monitor(directory: folder, defaults: defaults)
    defer { store.stop() }

    store.handle(.frame(try gradeFrame("C", active: false)))
    for tier in ["S+", "S+", "A", "—", "A", "S+"] {
        store.handle(.frame(try gradeFrame(tier)))
    }
    #expect(store.barDecode == "548 t/s")
    #expect(store.engine?.liveGrade?.tier == "S+")
    store.handle(.frame(try gradeFrame(online: false)))
    #expect(store.barDecode == nil && store.badge == "离线")
    store.handle(.frame(try gradeFrame(loaded: true)))
    #expect(store.badge == "已加载")
    #expect(store.lastGrades.total == 0)
    store.handle(.frame(try gradeFrame("S+")))
    store.handle(.frame(try gradeFrame("B", active: false)))
    store.handle(.frame(try gradeFrame("S+")))
    store.handle(.frame(try gradeFrame()))
    #expect(store.barDecode == nil && store.badge == "待机")
    #expect(store.lastGrades.byTier == ["S+": 3, "A": 1])
    #expect(store.history.series.isEmpty)

    store.handle(.frame(try gradeFrame()))
    store.handle(.frame(try gradeFrame("—")))
    store.handle(.frame(try gradeFrame()))
    #expect(store.lastGrades.total == 4)
    let next = Monitor(directory: folder, defaults: defaults)
    defer { next.stop() }
    #expect(next.lastGrades == store.lastGrades)
    next.handle(.frame(try gradeFrame("C", active: false, tokens: 0)))
    next.handle(.frame(try gradeFrame("S", active: false, tokens: 20)))
    next.handle(.frame(try gradeFrame("B", active: false, tokens: 20)))
    next.handle(.frame(try gradeFrame()))
    #expect(next.lastGrades.byTier == ["S": 1])
    #expect(defaults.dictionary(forKey: "lastGradeCounts") as? [String: Int] == ["S": 1])
}

@Test @MainActor func syntheticStandbyRecap() throws {
    let suite = "OMLXLiveTests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    try Data("""
        {"total_requests":1234,"total_prompt_tokens":2300000,"total_cached_tokens":990000,
         "total_completion_tokens":1200000,"per_model":{}}
        """.utf8).write(to: folder.appendingPathComponent("stats.json"))
    let examples = [[:], ["S+": 17, "S": 11, "A": 6, "B": 3, "C": 1], ["S+": 5421, "A": 32]]
    for (index, counts) in examples.enumerated() {
        defaults.set(counts, forKey: "lastGradeCounts")
        let store = Monitor(directory: folder, defaults: defaults)
        defer { store.stop() }
        store.handle(.frame(try gradeFrame()))
        #expect(store.lastGrades.byTier == counts)
        #expect(store.usage?.totalRequests == 1234)
        let panel = MenuPanel(store: store, open: {}).environment(\.colorScheme, .dark)
        let window = Dashboard(store: store).frame(width: 696, height: 478).environment(\.colorScheme, .light)
        let compact = try #require(ImageRenderer(content: panel).cgImage)
        #expect(compact.width == 362 && compact.height < 500)
        #expect(ImageRenderer(content: window).cgImage != nil)
        if let dest = ProcessInfo.processInfo.environment["OMLX_TEST_RENDER_DIR"] {
            let preview = VStack(spacing: 12) {
                Standby(store: store, compact: true).frame(width: 328).environment(\.colorScheme, .dark)
                Standby(store: store).frame(width: 648).environment(\.colorScheme, .light)
            }.padding(12).background(Color.gray.opacity(0.12))
            let renderer = ImageRenderer(content: preview)
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: dest).appendingPathComponent("standby-\(index).png"))
        }
    }
}
