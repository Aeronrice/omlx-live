import Foundation

package enum FeedEvent: Sendable {
    case frame(Snapshot)
    case failed(String)
}

/// A single unbuffered CLI keeps its sliding window across refreshes.
/// Read stdout only. Python owns oMLX authentication and engine discovery.
@MainActor
package final class MonitorSource {
    private var worker: Process?
    private var task: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var lastFrame = ContinuousClock.now
    private var pipe: Pipe?
    private var finish: (() -> Void)?
    private let script: URL
    private let python: URL?
    private let receive: (FeedEvent) -> Void

    package init(script: URL, receive: @escaping (FeedEvent) -> Void) {
        self.script = script
        self.receive = receive
        let files = FileManager.default
        self.python = ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"]
            .first { files.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    package func start(interval: Int) {
        stop()
        guard let python else {
            receive(.failed("找不到 Python 3，请先安装 Python 3。"))
            return
        }
        guard FileManager.default.isReadableFile(atPath: script.path) else {
            receive(.failed("缺少内置的 omlx-live，请重新安装应用。"))
            return
        }
        let process = Process()
        let output = Pipe()
        process.executableURL = python
        process.arguments = ["-I", "-B", "-u", script.path, "--watch", "--json", "--adaptive", "-i", String(interval)]
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory(),
                               "LANG": "en_US.UTF-8", "NO_PROXY": "localhost,127.0.0.1,::1"]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardOutput = output
        let (stream, writer) = AsyncStream<Data>.makeStream()
        output.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                writer.finish()
            } else {
                writer.yield(chunk)
            }
        }
        self.pipe = output
        self.finish = { writer.finish() }
        do {
            try process.run()
        } catch {
            stop()
            receive(.failed("无法启动采集进程，请检查 Python 3 和 omlx-live。"))
            return
        }
        self.worker = process
        lastFrame = .now
        task = Task { [weak self] in
            var buffer = Data()
            for await chunk in stream {
                guard !Task.isCancelled, let self else { return }
                buffer.append(chunk)
                while let newline = buffer.firstIndex(of: 10) {
                    let data = buffer.prefix(upTo: newline)
                    buffer.removeSubrange(...newline)
                    if data.isEmpty { continue }
                    guard let snapshot = try? Snapshot.read(data) else {
                        self.fail("读不到有效的监控数据，请检查 omlx-live 的 JSON 输出。")
                        return
                    }
                    self.lastFrame = .now
                    self.receive(.frame(snapshot))
                    if Task.isCancelled { return }
                }
                if buffer.count > 4_194_304 {
                    self.fail("单次采样数据过大，正在重新连接。")
                    return
                }
            }
            if !Task.isCancelled { self?.fail("采集进程已退出，正在重新连接。") }
        }
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                guard let self else { return }
                if self.lastFrame.duration(to: .now) > .seconds(15) {
                    self.fail("采集超时，正在重新连接。")
                    return
                }
            }
        }
    }

    private func fail(_ message: String) {
        stop()
        receive(.failed(message))
    }

    package func stop() {
        watchdog?.cancel()
        task?.cancel()
        task = nil
        watchdog = nil
        pipe?.fileHandleForReading.readabilityHandler = nil
        finish?()
        finish = nil
        if let process = worker, process.isRunning {
            process.terminate()
            // The CLI handles SIGTERM at its next tick. Bound a stuck process to that tick.
            Task {
                try? await Task.sleep(for: .seconds(4))
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
        worker = nil
        pipe = nil
    }
}
