import Testing
import Foundation
@testable import LiveCore

private func frame(_ contents: String = "", at time: Int = 1) throws -> Snapshot {
    try Snapshot.read(Data("""
    {"timestamp":\(time),"omlx":{"ok":true,"loaded_models":[]},"engines":[\(contents)]}
    """.utf8))
}

@Test func noEngine() throws {
    let snapshot = try frame()
    #expect(snapshot.omlx.ok && snapshot.select(nil) == nil)
    #expect(snapshot.waitingForModel)
}

private let idle = """
{"pid":1,"port":8001,"model":"Idle","ready":true,
 "decode":{"tokens_per_second":105.5,"output_tokens":900},
 "scheduler":{"decoding":0,"prefilling":0},"active_requests":[]}
"""
private let busy = """
{"pid":2,"port":8002,"model":"Active","ready":true,
 "live_grade":{"tier":"S","basis":"窗口","score":80,"components":{"decode":82.5}},
 "decode":{"tokens_per_second":101.1,"output_tokens":100,"window_tps":122.8,
 "current":{"valid":true,"tokens_per_second":120.4}},
 "prefill":{"input_tokens":2000,"window_tps":1200.0,"tokens_per_second":1234.0},
 "draft_acceptance":{"drafted_tokens":100,"window_rate":0.45,"cumulative_rate":0.38,
 "last_batch":{"valid":true,"drafted_tokens":5,"accepted_draft_tokens":2}},
 "memory":{"current_bytes":2147483648},"ttft_ms":{"samples":1,"p50":420.0},
 "scheduler":{"prefilling":0,"decoding":1},"active_requests":[{"phase":"decode","generated_tokens":100}]}
"""

@Test func windowAndMenu() throws {
    let e = try #require(frame(busy).engines.first)
    #expect(e.ready == true)
    #expect(e.activeCount == 1)
    #expect(e.decoding)
    #expect(e.ttftMs?.median == 420)
    #expect(e.liveGrade?.components?["decode"] == 82.5)
    #expect(Metric.decode.window(e) == 122.8)
    #expect(Metric.decode.cumulative(e) == 101.1)
    #expect(Metric.decode.batch(e) == 120.4)
    #expect(Metric.draft.batch(e) == 0.4)
    #expect(Metric.draft.cumulative(e) == 0.38)
    #expect(Format.decodeSpeed(Metric.decode.window(e)) == "123 t/s")
    #expect(Format.decodeSpeed(999) == "999 t/s")
    #expect(Format.decodeSpeed(999.9) == "999 t/s")
    #expect(Format.decodeSpeed(1000) == "1.0K t/s")
    #expect(Format.decodeSpeed(1250) == "1.2K t/s")
    #expect(Format.decodeSpeed(10_000) == "10.0K t/s")
    #expect(Format.decodeSpeed(4.1) == "4.1 t/s")
    #expect(Format.decodeSpeed(nil) == "— t/s")
    #expect(e.liveGrade?.tier == "S")
    #expect(Metric.draft.window(e) == 0.45)
    #expect(Metric.prefill.window(e) == 1200)
    #expect(Format.memory(e.memory?.currentBytes) == "2.0 GiB")
}

@Test func prefillAndQuiet() throws {
    let pre = try #require(frame("""
    {"pid":3,"port":3,"model":"P","active_requests":[{"phase":"prefill"}],
    "prefill":{"input_tokens":700,"window_tps":2400}}
    """).engines.first)
    #expect(Metric.prefill.window(pre) == 2400)
    #expect(Format.decodeSpeed(Metric.decode.window(pre)) == "— t/s")
    let engine = try #require(frame(idle).engines.first)
    #expect(engine.state == "空闲")
    #expect(Metric.decode.window(engine) == nil)
    #expect(Metric.decode.cumulative(engine) == 105.5)
    #expect(Metric.prefill.cumulative(engine) == nil)
}

@Test func selectionAndFailure() throws {
    let errored = #"{"pid":3,"port":8003,"model":"Broken","error":"timeout"}"#
    let value = try frame([errored, idle, busy].joined(separator: ","))
    #expect(value.select(nil)?.model == "Active")
    #expect(value.select("1:8001")?.model == "Idle")
    #expect(value.select("3:8003")?.unavailable == true)
    #expect(value.select("expired")?.model == "Active")
    let offline = try Snapshot.read(Data(#"{"timestamp":1,"omlx":{"ok":false,"error":"HTTP Error 403"},"engines":[]}"#.utf8))
    #expect(offline.omlx.authFailed)
    #expect(throws: DecodingError.self) { try Snapshot.read(Data("not json".utf8)) }
}

@Test func historyPurgesOldSamplesAndRolledBackCounters() throws {
    var history = History()
    try history.record(frame(busy, at: 10))
    try history.record(frame(busy, at: 15))
    #expect(history.series["2:8002"]?.count == 2)
    #expect(history.series["2:8002"]?.last?.values[.decode] == 122.8)
    try history.record(frame(busy, at: 74))
    #expect(history.series["2:8002"]?.first?.time == 15)
    try history.record(frame(busy.replacingOccurrences(of: "output_tokens\":100", with: "output_tokens\":5"), at: 75))
    #expect(history.series["2:8002"]?.count == 1)
    try history.record(frame())
    #expect(history.series.isEmpty)
}

@Test func usageAndFormat() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: path) }
    try Data("""
    {"total_requests":10,"total_prompt_tokens":200,"total_cached_tokens":98,"total_completion_tokens":500,
    "per_model":{"Demo-Model":{"prompt_tokens":200,"cached_tokens":98,"completion_tokens":500,"requests":10}}}
    """.utf8).write(to: path)
    let usage = try Usage.read(from: path)
    #expect(usage.perModel["Demo-Model"]?.completionTokens == 500)
    #expect(Format.percent(usage.cacheRatio) == "49.0%")
    #expect(Format.ms(1010) == "1.01 s")
    #expect(Format.count(12345) == "12,345")
    #expect(Format.ms(nil) == "—")
}
