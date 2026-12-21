import Foundation
import Observation
import LiveCore

@Observable @MainActor
final class Monitor {
    private(set) var frame: Snapshot?
    private(set) var usage: Usage?
    private(set) var history = History()
    private(set) var failure: String?
    private(set) var paused = false
    var pinned: String? { didSet { updateBar?() } }
    var mode: BarMode {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: "barMode")
            updateBar?()
        }
    }
    var interval: Int {
        didSet {
            UserDefaults.standard.set(interval, forKey: "interval")
            if !paused { connect() }
        }
    }

    @ObservationIgnored var updateBar: (() -> Void)?
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var nextUsageCheck = Date.distantPast
    @ObservationIgnored private var lastUsageDate: Date?
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private lazy var source: MonitorSource = {
        // Run the helper sealed into this bundle. Never execute a script from the data directory.
        let script = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/omlx-live")
        return MonitorSource(script: script) { [weak self] event in self?.handle(event) }
    }()

    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".omlx")) {
        self.directory = directory
        let defaults = UserDefaults.standard
        mode = BarMode(rawValue: defaults.string(forKey: "barMode") ?? "") ?? .summary
        let seconds = defaults.integer(forKey: "interval")
        interval = [1, 2, 3].contains(seconds) ? seconds : 1
    }

    var engine: Engine? { frame?.select(pinned) }
    var online: Bool { frame?.omlx.ok == true }
    var badge: String {
        if paused { return "已暂停" }
        if failure != nil { return "采集异常" }
        guard let frame else { return "连接中" }
        if !frame.omlx.ok { return frame.omlx.authFailed ? "认证失败" : "离线" }
        if frame.engines.isEmpty { return frame.omlx.loadedModels?.isEmpty == false ? "已加载" : "待机" }
        return engine?.state ?? "在线"
    }

    var message: (title: String, detail: String) {
        if paused { return ("已暂停监控", "恢复采集后会重新计算 5 秒窗口。") }
        if let failure { return ("暂时无法采集", failure) }
        guard let frame else { return ("正在连接 oMLX", "正在查找本机运行的 Splash 引擎。") }
        if engine?.unavailable == true {
            return ("无法读取引擎状态", "请检查 Splash 引擎是否就绪，App 会自动重试。")
        }
        if !frame.omlx.ok {
            if frame.omlx.authFailed { return ("oMLX 认证失败", "请检查 oMLX 中的 API 设置，然后重新连接。") }
            return ("oMLX 未连接", "请确认本机 oMLX 服务已启动。监控会自动重连。")
        }
        if let loaded = frame.omlx.loadedModels, !loaded.isEmpty {
            return ("未检测到 Splash 引擎", "已加载 " + loaded.joined(separator: "、"))
        }
        return ("等待模型加载", "加载 Splash 模型后，实时速度和等级会自动显示。")
    }

    var barTitle: String { mode.title(engine: engine, fallback: badge) }

    var tooltip: String {
        guard let engine, !engine.unavailable else { return "oMLX Live · " + message.title }
        var lines = [engine.model + " · " + engine.state]
        if let grade = engine.liveGrade, let score = grade.score {
            lines.append("等级 \(grade.tier) · \(Format.number(score)) 分（\(grade.basis ?? "综合")）")
        }
        for metric in Metric.allCases {
            let value = metric.window(engine)
            let basis = value == nil ? "累计" : "近 5 秒"
            lines.append("\(metric.rawValue)  " + Format.rate(value ?? metric.cumulative(engine), metric: metric) + "（\(basis)）")
        }
        return lines.joined(separator: "\n")
    }

    func connect() {
        paused = false
        retry?.cancel()
        failure = nil
        frame = nil
        history = History()
        updateBar?()
        readUsage()
        source.start(interval: interval)
    }

    func togglePause() {
        if paused { connect(); return }
        stop()
        frame = nil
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
            failure = nil
            frame = snapshot
            if let selected = pinned, !snapshot.engines.contains(where: { $0.id == selected }) { pinned = nil }
            history.record(snapshot)
            if Date() > nextUsageCheck { readUsage() }
        case .failed(let message):
            frame = nil
            history = History()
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
