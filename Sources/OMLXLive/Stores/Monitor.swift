import Foundation
import Observation
import LiveCore

@Observable @MainActor
final class Monitor {
    private(set) var frame: Snapshot?
    private(set) var lastUpdate: Date?
    var effectiveInterval: Int { frame?.pollInterval ?? interval }
    private(set) var usage: Usage?
    private(set) var history = History()
    private(set) var lastGrades: GradeCounts
    private(set) var failure: String?
    private(set) var paused = false
    private(set) var selection: EngineSelection?
    var pinned: String? {
        get { selection?.id }
        set {
            selection = newValue.flatMap { id in
                frame?.engines.first { $0.id == id }.map(EngineSelection.init)
            }
            updateBar?()
        }
    }
    var interval: Int {
        didSet {
            defaults.set(interval, forKey: "interval")
            if !paused { connect() }
        }
    }

    @ObservationIgnored var updateBar: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var gradeRun = GradeRun()
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var nextUsageCheck = Date.distantPast
    @ObservationIgnored private var lastUsageDate: Date?
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private lazy var source: MonitorSource = {
        // Run the helper sealed into this bundle. Never execute a script from the data directory.
        let script = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/omlx-live")
        return MonitorSource(script: script) { [weak self] event in self?.handle(event) }
    }()

    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".omlx"),
         defaults: UserDefaults = .standard) {
        self.directory = directory
        self.defaults = defaults
        lastGrades = GradeCounts(defaults.dictionary(forKey: "lastGradeCounts") as? [String: Int] ?? [:])
        let seconds = defaults.integer(forKey: "interval")
        interval = [1, 2, 3].contains(seconds) ? seconds : 1
    }

    var engine: Engine? {
        guard let selection else { return frame?.select(nil) }
        // A temporarily missing pin must not display or grade another model.
        return frame?.engines.first { EngineSelection($0) == selection }
    }
    var online: Bool { frame?.omlx.ok == true }
    var badge: String {
        if paused { return "已暂停" }
        if failure != nil { return "采集异常" }
        guard let frame else { return "连接中" }
        if !frame.omlx.ok { return frame.omlx.authFailed ? "认证失败" : "离线" }
        if let engine { return engine.state }
        return frame.omlx.loadedModels?.isEmpty == false ? "已加载" : "待机"
    }

    var message: (title: String, detail: String) {
        if paused { return ("已暂停监控", "恢复后会重新采集实时指标。") }
        if let failure { return ("暂时无法采集", failure) }
        guard let frame else { return ("正在连接 oMLX", "正在查找本机的 oMLX 和 Splash 引擎。") }
        if engine?.unavailable == true {
            return ("无法读取引擎状态", "请检查 Splash 引擎是否就绪，App 会自动重试。")
        }
        if !frame.omlx.ok {
            if frame.omlx.authFailed { return ("oMLX 认证失败", "请检查 oMLX 中的 API 设置，然后重新连接。") }
            return ("oMLX 未连接", "请确认本机 oMLX 服务已启动。监控会自动重连。")
        }
        if let loaded = frame.omlx.loadedModels, !loaded.isEmpty {
            return ("暂时无法读取运行时", "已加载 " + loaded.joined(separator: "、"))
        }
        return ("等待模型加载", "加载 oMLX 或 Splash 模型后，实时速度和等级会自动显示。")
    }

    var barDecode: String? {
        guard let engine, !engine.unavailable, engine.ready != false else { return nil }
        return Format.decodeSpeed(Metric.decode.window(engine))
    }

    func connect() {
        paused = false
        retry?.cancel()
        failure = nil
        frame = nil
        lastUpdate = nil
        history.interrupt()
        updateBar?()
        readUsage()
        source.start(interval: interval)
    }

    func togglePause() {
        if paused { connect(); return }
        stop()
        frame = nil
        lastUpdate = nil
        failure = nil
        paused = true
        updateBar?()
    }

    func stop() {
        retry?.cancel()
        source.stop()
    }

    func handle(_ event: FeedEvent) {
        switch event {
        case .frame(let snapshot):
            lastUpdate = Date(timeIntervalSince1970: snapshot.timestamp)
            if Date() > nextUsageCheck { readUsage() }
            // Repeated empty frames only advance the footer clock. Offline
            // history still expires normally while a pinned model is missing.
            if snapshot.engines.isEmpty, let frame, frame.engines.isEmpty,
               frame.omlx == snapshot.omlx, frame.pollInterval == snapshot.pollInterval {
                if !history.series.isEmpty { history.record(snapshot) }
                return
            }
            retry?.cancel()
            retry = nil
            failure = nil
            frame = snapshot
            if let selection { self.selection = selection.resolved(in: snapshot) }
            history.record(snapshot)
            if snapshot.waitingForModel {
                if let completed = gradeRun.finish() {
                    lastGrades = completed
                    defaults.set(completed.byTier, forKey: "lastGradeCounts")
                }
            } else if let engine, snapshot.omlx.ok {
                gradeRun.observe(engine)
            }
        case .failed(let message):
            frame = nil
            lastUpdate = nil
            history.interrupt()
            failure = message
            retry?.cancel()
            retry = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                guard let self, !paused else { return }
                source.start(interval: interval)
            }
        }
        updateBar?()
    }

    private func readUsage() {
        nextUsageCheck = Date().addingTimeInterval(5)
        let file = directory.appendingPathComponent("stats.json")
        guard let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else {
            usage = nil
            lastUsageDate = nil
            return
        }
        guard modified != lastUsageDate, let data = try? Usage.read(from: file) else { return }
        usage = data
        lastUsageDate = modified
    }
}
