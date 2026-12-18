import Foundation
import ZegCore

/// The queue owns the connection. Cancellation owns only the active request,
/// so a late timeout cannot interrupt a later dictation on the same worker.
private final class EditorOperation: @unchecked Sendable {
    private let lock = NSLock()
    private var active: Process?
    private var stopped = false

    func bind(_ process: Process) throws {
        try lock.withLock {
            guard !stopped else { throw CancellationError() }
            active = process
        }
    }

    func cancel() {
        lock.withLock {
            stopped = true
            if let active, active.isRunning { active.terminate() }
        }
    }

    func finish() -> Bool {
        lock.withLock {
            active = nil
            return !stopped
        }
    }
}

private final class EditorConnection {
    let process = Process()
    private let input = Pipe(), output = Pipe()
    private var buffer = Data()
    private let decoder = JSONDecoder()
    private(set) var backend = LlamaBackend.cpu
    private(set) var smartReady = false

    init(helper: URL, weights: URL, adapter: URL, operation: EditorOperation) throws {
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        process.arguments = ["-p", "(version 1)(allow default)(deny network*)", helper.path, weights.path, adapter.path]
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory()]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
        do {
            try operation.bind(process)
            guard case .ready(let name, let smart) = try receive(),
                  let backend = LlamaBackend(rawValue: name) else { throw SmartFailure.unavailable }
            self.backend = backend
            self.smartReady = smart
        } catch {
            close()
            throw error
        }
    }

    func close() {
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
        try? output.fileHandleForReading.close()
    }

    func write(_ message: EditorRequest) throws {
        var line = try JSONEncoder().encode(message)
        line.append(10)
        try input.fileHandleForWriting.write(contentsOf: line)
    }

    func receive() throws -> EditorReply {
        while true {
            if let end = buffer.firstIndex(of: 10) {
                let frame = buffer[..<end]
                buffer.removeSubrange(...end)
                return try decoder.decode(EditorReply.self, from: frame)
            }
            // The producer keeps this pipe open for the next request.
            // Waiting for a full block or EOF would deadlock short replies.
            let more = output.fileHandleForReading.availableData
            guard !more.isEmpty, buffer.count + more.count <= 1_048_576 else { throw SmartFailure.unavailable }
            buffer.append(more)
        }
    }
}

final class SharedEditorClient: @unchecked Sendable, TranscriptNormalizing {
    let sharesSmartModel = true
    private let queue = DispatchQueue(label: "com.stephansturges.zeg.shared-editor", qos: .userInitiated)
    private let helper: URL, weights: URL, adapter: URL
    private var connection: EditorConnection?

    init(helper: URL, weights: URL, adapter: URL) {
        self.helper = helper
        self.weights = weights
        self.adapter = adapter
    }

    deinit { connection?.close() }

    private func disconnect() {
        connection?.close()
        connection = nil
    }

    func unload() async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.disconnect()
                continuation.resume()
            }
        }
    }

    private func perform<T: Sendable>(
        until deadline: DispatchTime,
        cancellation: S1MiniCancellationToken? = nil,
        _ action: @escaping @Sendable (EditorConnection) throws -> T
    ) async throws -> T {
        let operation = EditorOperation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async { [self] in
                    guard .now() < deadline, cancellation?.isCancelled != true else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
                    if cancellation == nil {
                        timer.schedule(deadline: deadline)
                    } else {
                        timer.schedule(deadline: .now() + .milliseconds(20), repeating: .milliseconds(20))
                    }
                    timer.setEventHandler {
                        if .now() >= deadline || cancellation?.isCancelled == true { operation.cancel() }
                    }
                    timer.resume()
                    defer { timer.cancel() }
                    do {
                        let channel: EditorConnection
                        if let current = connection, current.process.isRunning {
                            try operation.bind(current.process)
                            channel = current
                        } else {
                            disconnect()
                            channel = try EditorConnection(helper: helper, weights: weights, adapter: adapter, operation: operation)
                            connection = channel
                        }
                        let result = try action(channel)
                        guard operation.finish(), .now() < deadline else { throw SmartFailure.incomplete }
                        continuation.resume(returning: result)
                    } catch {
                        _ = operation.finish()
                        disconnect()
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: { operation.cancel() }
    }

    func prepare(modelURL: URL, selection: LlamaBackendSelection, warmUp: Bool, deadlineMilliseconds: Int) async throws -> LlamaBackend {
        guard modelURL.standardizedFileURL == weights.standardizedFileURL else { throw SmartFailure.unavailable }
        return try await perform(until: .now() + .milliseconds(deadlineMilliseconds)) { $0.backend }
    }

    func normalize(_ input: NormalizationInput, settings: CleanupSettings, cancellation: S1MiniCancellationToken,
                   deadlineMilliseconds: Int) async -> DictationOutcome {
        let policy = CleanupPolicy()
        guard settings.isEnabled else { return .insert(policy.fallback(for: input, reason: .modelUnavailable)) }
        let deadline = DispatchTime.now() + .milliseconds(deadlineMilliseconds)
        let reason: CleanupFallbackReason
        do {
            let reply = try await perform(until: deadline, cancellation: cancellation) { channel in
                try channel.write(.quick(String(input.text), input.format, settings.styling, deadline.uptimeNanoseconds))
                return try channel.receive()
            }
            guard !Task.isCancelled, !cancellation.isCancelled else { return .cancelled(input.sessionID) }
            switch reply {
            case .insert(let text): return .insert(policy.cleaned(for: input, text: text))
            case .recover(let failure): reason = failure
            default: reason = .invalidOutput
            }
        } catch {
            if Task.isCancelled || cancellation.isCancelled { return .cancelled(input.sessionID) }
            reason = .now() >= deadline ? .deadline : .modelUnavailable
        }
        return .recover(policy.fallback(for: input, reason: reason), reason)
    }

    func smart(_ source: String) async throws -> String {
        try await perform(until: .now() + .seconds(120)) { channel in
            guard channel.smartReady else { throw SmartFailure.unavailable }
            try channel.write(.smart(source))
            var bytes = Data()
            while true {
                switch try channel.receive() {
                case .piece(let piece):
                    bytes.append(piece)
                    guard bytes.count <= 65536 else { throw SmartFailure.incomplete }
                case .done(0):
                    guard let text = String(data: bytes, encoding: .utf8) else { throw SmartFailure.unsupported }
                    return text
                case .done(7): throw SmartFailure.tooLong
                case .done(6): throw SmartFailure.incomplete
                default: throw SmartFailure.unavailable
                }
            }
        }
    }
}
