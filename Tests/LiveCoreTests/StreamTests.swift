import Foundation
import Testing
@testable import LiveCore

@MainActor
private func runScript(_ code: String, count: Int) async throws -> [FeedEvent] {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("omlxtest-" + UUID().uuidString + ".py")
    try code.write(to: url, atomically: true, encoding: .utf8)
    var events: [FeedEvent] = []
    let source = MonitorSource(script: url) { event in events.append(event) }
    defer {
        source.stop()
        try? FileManager.default.removeItem(at: url)
    }
    source.start(interval: 1)
    for _ in 0..<100 {
        if events.count >= count { break }
        try await Task.sleep(for: .milliseconds(25))
    }
    return events
}

@Test @MainActor func partialAndMultipleFrames() async throws {
    let events = try await runScript(#"""
    import sys, time, json
    assert {"--json", "--watch", "--adaptive"} <= set(sys.argv)
    def data(i):
        return json.dumps({"timestamp":i, "omlx":{"ok":True}, "engines":[]})
    s = data(1)
    sys.stdout.write(s[:7])
    time.sleep(.04)
    sys.stdout.write(s[7:]+'\n'+data(2)+'\n')
    """#, count: 3)
    #expect(events.compactMap { if case .frame(let s) = $0 { s.timestamp } else { nil as Double? } } == [1, 2])
    guard case .failed = events.last else { Issue.record("Unexpected EOF was not reported"); return }
}

@Test @MainActor func malformedFrameAndMissingCLI() async throws {
    let events = try await runScript("print('bad-data')", count: 1)
    guard case .failed(let message) = events.first else { Issue.record("Bad data was accepted"); return }
    #expect(message.contains("JSON"))
    var missing: FeedEvent?
    let source = MonitorSource(script: URL(fileURLWithPath: "/nonexistent/omlx-live")) { missing = $0 }
    source.start(interval: 1)
    guard case .failed = missing else { Issue.record("Missing script was not reported"); return }
}
