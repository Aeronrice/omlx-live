import Foundation
import Testing
import LiveCore
@testable import OMLXLive

private let native = """
{"model":"Pinned","runtime":"omlx","port":8000,"ready":true,"scheduler":{"decoding":1},
 "decode":{"window_tps":42},"live_grade":{"tier":"A","score":65}}
"""

private let other = """
{"model":"Other","runtime":"omlx","port":8000,"ready":true,"scheduler":{"decoding":1},
 "decode":{"window_tps":90},"live_grade":{"tier":"S","score":80}}
"""

private func splash(_ pid: Int, unavailable: Bool = false) -> String {
    let status = unavailable ? #""error":"timeout""# : #""ready":true,"decode":{"window_tps":25}"#
    return #"{"model":"Pinned","runtime":"splash","pid":\#(pid),"port":8100,\#(status)}"#
}

private func poll(_ time: Int, _ engines: [String], online: Bool = true,
                  loaded: [String] = ["Pinned", "Other"]) throws -> Snapshot {
    let models = String(decoding: try JSONEncoder().encode(loaded), as: UTF8.self)
    return try Snapshot.read(Data("""
        {"timestamp":\(time),"omlx":{"ok":\(online),"loaded_models":\(models)},"engines":[\(engines.joined(separator: ","))]}
        """.utf8))
}

@MainActor
private func withMonitor(_ check: (Monitor) throws -> Void) throws {
    let suite = "OMLXLiveTests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    let monitor = Monitor(directory: folder, defaults: defaults)
    defer { monitor.stop() }
    try check(monitor)
}

@MainActor
@Test func standbyOnlyRefreshesClockUntilContentChanges() throws {
    try withMonitor { monitor in
        var updates = 0
        monitor.updateBar = { updates += 1 }
        monitor.handle(.frame(try poll(1, [native])))
        for tick in [2, 5, 8] {
            let idle = try Snapshot.read(Data("""
                {"timestamp":\(tick),"poll_interval":3.0,"omlx":{"ok":true,"loaded_models":[]},"engines":[]}
                """.utf8))
            monitor.handle(.frame(idle))
        }
        #expect(monitor.lastUpdate == Date(timeIntervalSince1970: 8))
        #expect(monitor.effectiveInterval == 3 && monitor.interval == 1)
        #expect(updates == 2 && monitor.lastGrades.byTier == ["A": 1])
        monitor.handle(.frame(try poll(11, [], online: false, loaded: [])))
        #expect(monitor.badge == "离线" && updates == 3)
        monitor.handle(.frame(try poll(16, [native])))
        #expect(monitor.effectiveInterval == 1 && monitor.barDecode == "42 t/s")
        monitor.togglePause()
        #expect(monitor.lastUpdate == nil && monitor.paused)
    }
}

@MainActor
@Test func pinSurvivesOfflineAndPartialFramesWithoutGradingAnotherModel() throws {
    try withMonitor { monitor in
        let first = try poll(1, [native, other])
        let id = try #require(first.engines.first?.id)
        monitor.handle(.frame(first))
        monitor.pinned = id
        monitor.handle(.frame(try poll(2, [], online: false, loaded: [])))
        #expect(monitor.pinned == id && monitor.badge == "离线")
        monitor.handle(.frame(try poll(3, [other])))
        #expect(monitor.pinned == id && monitor.engine == nil && monitor.barDecode == nil)
        #expect(monitor.badge == "已加载")
        monitor.handle(.frame(try poll(4, [other, native])))
        #expect(monitor.engine?.id == id && monitor.barDecode == "42 t/s")
        let points = try #require(monitor.history.series[id])
        #expect(points.map(\.time) == [1, 4] && points.last?.startsSegment == true)
        monitor.handle(.frame(try poll(5, [], loaded: [])))
        #expect(monitor.pinned == nil && monitor.history.series.isEmpty)
        #expect(monitor.lastGrades.byTier == ["A": 1])
    }
}

@MainActor
@Test func retryResumesWithinTheWindowWithoutDrawingAcrossFailure() throws {
    try withMonitor { monitor in
        monitor.handle(.frame(try poll(1, [native, other])))
        let id = try #require(monitor.engine?.id)
        monitor.pinned = id
        monitor.handle(.failed("模拟中断"))
        monitor.handle(.failed("重试失败"))
        #expect(monitor.history.series.isEmpty && monitor.engine == nil && monitor.pinned == id)
        monitor.handle(.frame(try poll(2, [other, native])))
        monitor.handle(.frame(try poll(3, [other, native])))
        let points = try #require(monitor.history.series[id])
        #expect(monitor.engine?.id == id && monitor.failure == nil)
        #expect(points.map(\.startsSegment) == [false, true, false])
        monitor.handle(.frame(try poll(4, [other], loaded: ["Other"])))
        #expect(monitor.pinned == nil && monitor.engine?.model == "Other")
        #expect(monitor.history.series[id] == nil)
    }
}

@MainActor
@Test func splashRestartsWithFreshHistoryAndKeepsThePinnedModel() throws {
    try withMonitor { monitor in
        monitor.handle(.frame(try poll(1, [other, splash(10)])))
        monitor.pinned = "10:8100"
        monitor.handle(.frame(try poll(2, [other, splash(10, unavailable: true)])))
        #expect(monitor.engine?.unavailable == true && monitor.barDecode == nil)
        monitor.handle(.frame(try poll(3, [other, splash(10)])))
        #expect(monitor.history.series["10:8100"]?.last?.startsSegment == true)
        monitor.handle(.frame(try poll(4, [other, splash(11)])))
        #expect(monitor.pinned == "11:8100" && monitor.barDecode == "25 t/s")
        #expect(monitor.history.series["10:8100"] == nil)
        #expect(monitor.history.series["11:8100"]?.map(\.time) == [4])
    }
}

@Test func missingEngineHistoryExpiresAfterSixtySeconds() throws {
    var history = History()
    try history.record(poll(1, [splash(10)]))
    try history.record(poll(61, []))
    #expect(history.series["10:8100"]?.count == 1)
    try history.record(poll(62, [], online: false, loaded: []))
    #expect(history.series.isEmpty)
    try history.record(poll(63, [splash(10)]))
    #expect(history.series["10:8100"]?.map(\.time) == [63])
}
