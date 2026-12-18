import ZegSmartDecode
import Dispatch
import Foundation

private final class QueueDeadlineGate<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Never>?
    private var resolved = false

    init(_ continuation: CheckedContinuation<Value, Never>) {
        self.continuation = continuation
    }

    func begin() -> Bool {
        lock.withLock { !resolved }
    }

    @discardableResult
    func resolve(_ value: Value, beforeResume: () -> Void = {}) -> Bool {
        let continuation = lock.withLock { () -> CheckedContinuation<Value, Never>? in
            guard !resolved else { return nil }
            resolved = true
            defer { self.continuation = nil }
            return self.continuation
        }
        guard let continuation else { return false }
        beforeResume()
        continuation.resume(returning: value)
        return true
    }
}

protocol S1MiniRuntimeSession: AnyObject, Sendable {
    var backend: LlamaBackend { get }
    func unload()
    func tokenCount(_ text: String, parseSpecial: Bool) throws -> Int
    func trustedPromptTokenCount(styling: CleanupStyling, format: CleanupFormat) throws -> Int
    func promptTokens(input: String, styling: CleanupStyling, format: CleanupFormat) throws -> [Int32]
    func generate(
        input: String,
        styling: CleanupStyling,
        format: CleanupFormat,
        maximumNewTokens: Int,
        cancellation: S1MiniCancellationToken,
        deadline: DispatchTime
    ) throws -> CleanupGenerationResult
    func warmUp(cancellation: S1MiniCancellationToken, deadline: DispatchTime) throws
}

extension LlamaModelSession: S1MiniRuntimeSession {}

private struct SessionTokenCounter: CleanupTokenCounting {
    let session: any S1MiniRuntimeSession

    func tokenCount(for text: String) throws -> Int {
        try session.tokenCount(text, parseSpecial: false)
    }
}

final class S1MiniQueueState: @unchecked Sendable {
    typealias Factory = @Sendable (URL, LlamaBackend) throws -> any S1MiniRuntimeSession

    private let factory: Factory
    private let policy: CleanupPolicy
    private let logger = PrivacySafeLogger(category: "Cleanup")
    private var outputCanonicalizer: (any CleanupOutputCanonicalizing)?
    fileprivate var session: (any S1MiniRuntimeSession)?
    private var modelURL: URL?
    private var sessionIsWarm = false
    private(set) var counters = CleanupResourceCounters()
    private(set) var metalDemoted = false

    init(
        policy: CleanupPolicy,
        outputCanonicalizer: (any CleanupOutputCanonicalizing)? = nil,
        factory: @escaping Factory
    ) {
        self.policy = policy
        self.outputCanonicalizer = outputCanonicalizer
        self.factory = factory
    }

    func prepare(
        modelURL: URL,
        requestedBackend: LlamaBackend,
        warmUp: Bool,
        deadline: DispatchTime
    ) throws -> LlamaBackend {
        let preferred = metalDemoted ? LlamaBackend.cpu : requestedBackend
        if let session,
           self.modelURL == modelURL,
           session.backend == preferred {
            if warmUp, !sessionIsWarm {
                do {
                    let cancellation = S1MiniCancellationToken()
                    try session.warmUp(cancellation: cancellation, deadline: deadline)
                    counters.warmups += 1
                    sessionIsWarm = true
                } catch {
                    unloadSessionOnly()
                    throw error
                }
            }
            return session.backend
        }

        unload()
        self.modelURL = modelURL
        do {
            return try loadAndWarm(
                modelURL: modelURL,
                backend: preferred,
                warmUp: warmUp,
                deadline: deadline
            )
        } catch {
            counters.failures += 1
            guard preferred == .metal else { throw error }
            metalDemoted = true
            logger.info(.cleanupBackendDemoted)
            unloadSessionOnly()
            return try loadAndWarm(
                modelURL: modelURL,
                backend: .cpu,
                warmUp: warmUp,
                deadline: deadline
            )
        }
    }

    func normalize(
        _ input: NormalizationInput,
        settings: CleanupSettings,
        cancellation: S1MiniCancellationToken,
        started: DispatchTime,
        deadline: DispatchTime
    ) -> DictationOutcome {
        guard settings.isEnabled else {
            return .insert(policy.fallback(for: input, reason: .modelUnavailable))
        }
        guard let session else {
            return .recover(
                policy.fallback(for: input, reason: .modelUnavailable),
                .modelUnavailable
            )
        }

        guard started < deadline else {
            return .recover(policy.fallback(for: input, reason: .deadline), .deadline)
        }
        do {
            return try execute(
                input,
                settings: settings,
                session: session,
                cancellation: cancellation,
                deadline: deadline
            )
        } catch let failure as LlamaGenerationFailure {
            counters.failures += 1
            if failure.error == .cancelled {
                return .cancelled(input.sessionID)
            }

            // A request can use up its budget waiting for disk or the queue.
            // Keep the warmed backend for the next request in that case.
            if session.backend == .metal, failure.error != .deadlineExceeded {
                metalDemoted = true
                logger.info(.cleanupBackendDemoted)
                let budget = deadline.uptimeNanoseconds - started.uptimeNanoseconds
                let elapsed = DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds
                if failure.producedTokens == 0,
                   elapsed < budget / 4,
                   let modelURL,
                   let cpu = try? replaceWithCPU(modelURL: modelURL, deadline: deadline) {
                    do {
                        return try execute(
                            input,
                            settings: settings,
                            session: cpu,
                            cancellation: cancellation,
                            deadline: deadline
                        )
                    } catch {
                        counters.failures += 1
                    }
                }
            }
            let reason = fallbackReason(for: failure.error)
            return .recover(policy.fallback(for: input, reason: reason), reason)
        } catch {
            counters.failures += 1
            return .recover(
                policy.fallback(for: input, reason: .generationFailed),
                .generationFailed
            )
        }
    }

    func demoteMetalIfNeeded(deadline: DispatchTime) {
        guard metalDemoted,
              session?.backend == .metal,
              let modelURL else { return }
        _ = try? replaceWithCPU(modelURL: modelURL, deadline: deadline)
    }

    func unload() {
        unloadSessionOnly()
        modelURL = nil
    }

    func tokenIDs(
        input: String,
        styling: CleanupStyling,
        format: CleanupFormat
    ) throws -> [Int32] {
        guard let session else { throw S1MiniError.modelLoadFailed }
        return try session.promptTokens(input: input, styling: styling, format: format)
    }

    private func execute(
        _ input: NormalizationInput,
        settings: CleanupSettings,
        session: any S1MiniRuntimeSession,
        cancellation: S1MiniCancellationToken,
        deadline: DispatchTime
    ) throws -> DictationOutcome {
        let promptTokens = try session.trustedPromptTokenCount(
            styling: settings.styling,
            format: input.format
        )
        guard !cancellation.isCancelled else { return .cancelled(input.sessionID) }
        let original = String(input.text)
        let repaired = input.format == .proseGeneral ? EnglishProse.repairingHesitations(original) : original
        if repaired.isEmpty, !original.isEmpty {
            return .insert(policy.cleaned(for: input, text: ""))
        }
        // Keep local repairs around named hesitations, quotations and
        // deliberate repeats without inviting S1 to delete the example too.
        // Decide before generation so a model failure always returns the
        // original transcript and structured commands keep their own plan.
        let preserveWording = repaired != original && EnglishProse.needsLiteralWording(original, repaired: repaired)
        let plan: CleanupExecutionPlan = try preserveWording ? .localProse : policy.plan(
            input: repaired == original ? input : normalizationInput(for: repaired, source: input),
            promptTokenCount: promptTokens,
            tokenCounter: SessionTokenCounter(session: session)
        )
        switch plan {
        case .localProse:
            // A literal example shouldn't prevent a long dictation from
            // receiving the usual paragraph breaks.
            let text = ProseLayout.paragraphs(repaired)
            guard !cancellation.isCancelled else { return .cancelled(input.sessionID) }
            guard text != original, policy.outputTextIsSafe(text, source: original) else {
                let reason: CleanupFallbackReason = preserveWording ? .invalidOutput : .inputTooLong
                return .recover(policy.fallback(for: input, reason: reason), reason)
            }
            return .insert(policy.cleaned(for: input, text: text))
        case let .fallback(reason):
            return .recover(policy.fallback(for: input, reason: reason), reason)
        case let .singlePass(chunk):
            let generated = try generate(
                chunk,
                source: input,
                settings: settings,
                session: session,
                cancellation: cancellation,
                deadline: deadline
            )
            return generated
        case let .chunks(chunks):
            var joined = ""
            var totalOutputTokens = 0
            for chunk in chunks {
                let chunkInput = normalizationInput(for: chunk.text, source: input)
                let generation = try session.generate(
                    input: chunk.text,
                    styling: settings.styling,
                    format: .proseGeneral,
                    maximumNewTokens: chunk.budget.maximumNewTokens,
                    cancellation: cancellation,
                    deadline: deadline
                )
                counters.generations += 1
                switch policy.validate(generation, for: chunkInput, budget: chunk.budget) {
                case let .accepted(text):
                    if !text.isEmpty {
                        if !joined.isEmpty { joined += chunk.separatorBefore }
                        joined += text
                    }
                    totalOutputTokens += generation.outputTokens
                case let .fallback(reason):
                    return .recover(policy.fallback(for: input, reason: reason), reason)
                }
            }
            let aggregateBudget = CleanupTokenBudget(
                inputTokens: chunks.reduce(0) { $0 + $1.budget.inputTokens },
                maximumNewTokens: chunks.reduce(0) { $0 + $1.budget.maximumNewTokens }
            )
            let aggregate = CleanupGenerationResult(
                text: joined,
                outputTokens: totalOutputTokens,
                reachedEndOfGeneration: true
            )
            switch policy.validate(aggregate, for: input, budget: aggregateBudget) {
            case let .accepted(text): return accept(text, for: input)
            case let .fallback(reason):
                return .recover(policy.fallback(for: input, reason: reason), reason)
            }
        }
    }

    private func generate(
        _ chunk: NormalizationChunk,
        source: NormalizationInput,
        settings: CleanupSettings,
        session: any S1MiniRuntimeSession,
        cancellation: S1MiniCancellationToken,
        deadline: DispatchTime
    ) throws -> DictationOutcome {
        let generation = try session.generate(
            input: chunk.text,
            styling: settings.styling,
            format: source.format,
            maximumNewTokens: chunk.budget.maximumNewTokens,
            cancellation: cancellation,
            deadline: deadline
        )
        counters.generations += 1
        switch policy.validate(generation, for: source, budget: chunk.budget) {
        case let .accepted(text): return accept(text, for: source)
        case let .fallback(reason):
            return .recover(policy.fallback(for: source, reason: reason), reason)
        }
    }

    private func normalizationInput(
        for text: String,
        source: NormalizationInput
    ) -> NormalizationInput {
        let transcript = FinalTranscript(sessionID: source.sessionID, text: text)
        return NormalizationInput(
            parse: DirectiveParse(
                source: transcript,
                directive: nil,
                format: .proseGeneral,
                payloadUTF8Offset: 0
            )
        )
    }

    private func accept(_ text: String, for input: NormalizationInput) -> DictationOutcome {
        let numbered = outputCanonicalizer?.canonicalize(
            text,
            source: String(input.text)
        ).text ?? text
        let candidate = switch input.format {
        case .proseGeneral: ProseLayout.paragraphs(numbered)
        case .listGeneral: EnglishList.layout(numbered, source: input.text)
        case .proseEmail: numbered
        }
        let selected: String
        if candidate != text,
           policy.outputTextIsSafe(candidate, source: String(input.text)) {
            selected = candidate
        } else {
            selected = text
        }
        let original = String(input.text)
        if TranscriptFidelity.missingFigure(in: selected, source: original) {
            if let comparison = TranscriptFidelity.correctedComparison(original),
               !TranscriptFidelity.missingFigure(in: comparison, source: original),
               policy.outputTextIsSafe(comparison, source: original) {
                return .insert(policy.cleaned(for: input, text: comparison))
            }
            return .recover(policy.fallback(for: input, reason: .invalidOutput), .invalidOutput)
        }
        return .insert(policy.cleaned(for: input, text: selected))
    }

    private func replaceWithCPU(modelURL: URL, deadline: DispatchTime) throws -> any S1MiniRuntimeSession {
        unloadSessionOnly()
        _ = try loadAndWarm(
            modelURL: modelURL,
            backend: .cpu,
            warmUp: false,
            deadline: deadline
        )
        guard let session else { throw S1MiniError.modelLoadFailed }
        return session
    }

    private func loadAndWarm(
        modelURL: URL,
        backend: LlamaBackend,
        warmUp: Bool,
        deadline: DispatchTime
    ) throws -> LlamaBackend {
        if outputCanonicalizer == nil {
            outputCanonicalizer = SpokenNumberCanonicalizer()
        }
        let loaded = try factory(modelURL, backend)
        session = loaded
        sessionIsWarm = false
        counters.modelLoads += 1
        counters.contextCreations += 1
        do {
            if warmUp {
                let cancellation = S1MiniCancellationToken()
                try loaded.warmUp(cancellation: cancellation, deadline: deadline)
                counters.warmups += 1
                sessionIsWarm = true
            }
        } catch {
            loaded.unload()
            session = nil
            throw error
        }
        return backend
    }

    private func unloadSessionOnly() {
        session?.unload()
        session = nil
        sessionIsWarm = false
    }

    private func fallbackReason(for error: S1MiniError) -> CleanupFallbackReason {
        switch error {
        case .cancelled: .cancelled
        case .deadlineExceeded: .deadline
        case .outputTruncated: .truncated
        case .invalidModelAsset, .modelLoadFailed: .modelUnavailable
        case .contextCreationFailed: .backendUnavailable
        case .tokenizerFailure, .promptContractViolation, .decodeFailed: .generationFailed
        }
    }
}

public actor S1MiniNormalizer {
    private let queue = DispatchQueue(label: "com.stephansturges.zeg.s1-mini")
    private let state: S1MiniQueueState
    private let logger = PrivacySafeLogger(category: "Cleanup")
    private let signposter = PrivacySafeSignposter(category: "Cleanup")

    public init(policy: CleanupPolicy = CleanupPolicy()) {
        state = S1MiniQueueState(policy: policy) { modelURL, backend in
            try LlamaModelSession(
                modelURL: modelURL,
                backend: backend,
                contextTokens: policy.limits.contextTokens
            )
        }
    }

    init(
        policy: CleanupPolicy,
        outputCanonicalizer: (any CleanupOutputCanonicalizing)? = nil,
        runtimeFactory: @escaping S1MiniQueueState.Factory
    ) {
        state = S1MiniQueueState(
            policy: policy,
            outputCanonicalizer: outputCanonicalizer,
            factory: runtimeFactory
        )
    }

    @discardableResult
    public func prepare(
        modelURL: URL,
        selection: LlamaBackendSelection = .production(),
        warmUp: Bool = true,
        deadlineMilliseconds: Int = 30_000
    ) async throws -> LlamaBackend {
        precondition(deadlineMilliseconds > 0)
        logger.info(.cleanupPreparationStarted)
        let state = self.state
        let deadline = DispatchTime.now() + .milliseconds(deadlineMilliseconds)
        let backend = try await enqueue(qos: .utility) {
            try state.prepare(
                modelURL: modelURL,
                requestedBackend: selection.selected,
                warmUp: warmUp,
                deadline: deadline
            )
        }
        logger.info(.cleanupPreparationCompleted)
        return backend
    }

    public func normalize(
        _ input: NormalizationInput,
        settings: CleanupSettings,
        cancellation: S1MiniCancellationToken = S1MiniCancellationToken(),
        deadlineMilliseconds: Int = 2_000
    ) async -> DictationOutcome {
        precondition(deadlineMilliseconds > 0)
        logger.info(.cleanupGenerationStarted)
        logger.info(.cleanupQueueSubmitted)
        let queueInterval = signposter.begin(.cleanupQueueSubmitted)
        let state = self.state
        let logger = self.logger
        let started = DispatchTime.now()
        let deadline = started + .milliseconds(deadlineMilliseconds)
        let deadlineFallback = DictationOutcome.recover(
            CleanupPolicy().fallback(for: input, reason: .deadline),
            .deadline
        )
        let outcome: DictationOutcome = await enqueue(
            qos: .userInitiated,
            deadline: deadline,
            timeout: deadlineFallback,
            onTimeout: { cancellation.cancel() }
        ) {
            logger.info(.cleanupQueueEntered)
            return state.normalize(
                input,
                settings: settings,
                cancellation: cancellation,
                started: started,
                deadline: deadline
            )
        }
        signposter.end(.cleanupSelectionCompleted, queueInterval)
        logger.info(.cleanupSelectionCompleted)

        queue.async(qos: .utility) {
            state.demoteMetalIfNeeded(deadline: .now() + .seconds(30))
        }
        switch outcome {
        case .insert:
            logger.info(.cleanupGenerationCompleted)
        case .cancelled:
            logger.info(.cleanupCancelled)
        case .recover:
            logger.info(.cleanupFallback)
        }
        return outcome
    }

    public func unload() async {
        let state = self.state
        _ = try? await enqueue(qos: .utility) { state.unload() }
    }

    public func resourceCounters() async -> CleanupResourceCounters {
        let state = self.state
        return (try? await enqueue(qos: .utility) { state.counters }) ?? CleanupResourceCounters()
    }

    func tokenIDs(
        input: String,
        styling: CleanupStyling,
        format: CleanupFormat
    ) async throws -> [Int32] {
        let state = self.state
        return try await enqueue(qos: .userInitiated) {
            try state.tokenIDs(input: input, styling: styling, format: format)
        }
    }

    private func enqueue<Value: Sendable>(
        qos: DispatchQoS.QoSClass,
        operation: @escaping @Sendable () throws -> Value
    ) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            let item = DispatchWorkItem(
                qos: DispatchQoS(qosClass: qos, relativePriority: 0)
            ) {
                do { continuation.resume(returning: try operation()) }
                catch { continuation.resume(throwing: error) }
            }
            queue.async(execute: item)
        }
    }

    private func enqueue<Value: Sendable>(
        qos: DispatchQoS.QoSClass,
        deadline: DispatchTime,
        timeout: Value,
        onTimeout: @escaping @Sendable () -> Void,
        operation: @escaping @Sendable () -> Value
    ) async -> Value {
        await withCheckedContinuation { continuation in
            let gate = QueueDeadlineGate(continuation)
            let deadlineItem = DispatchWorkItem(
                qos: DispatchQoS(qosClass: qos, relativePriority: 0)
            ) {
                // Claim the deadline result before signalling the worker.
                // A late timer must leave a completed request alone.
                gate.resolve(timeout, beforeResume: onTimeout)
            }
            let item = DispatchWorkItem(
                qos: DispatchQoS(qosClass: qos, relativePriority: 0)
            ) {
                guard gate.begin() else { return }
                if gate.resolve(operation()) {
                    deadlineItem.cancel()
                }
            }
            queue.async(execute: item)
            DispatchQueue.global(qos: qos).asyncAfter(
                deadline: deadline,
                execute: deadlineItem
            )
        }
    }
}

/// Confined to the helper's serial request loop. The adapter is attached only
/// to the second context. The two contexts share one mapping of the base.
package final class SharedEditorRuntime {
    private let state = S1MiniQueueState(policy: CleanupPolicy()) { url, backend in
        try LlamaModelSession(modelURL: url, backend: backend)
    }
    package let backend: LlamaBackend
    private var smartContext: OpaquePointer? { (state.session as? LlamaModelSession)?.smartContext }
    package var smartReady: Bool { smartContext != nil }

    package init(modelURL: URL, adapter: URL) throws {
        backend = try state.prepare(
            modelURL: modelURL, requestedBackend: LlamaBackendSelection.production().selected,
            warmUp: true, deadline: .now() + .seconds(30)
        )
        if backend == .metal, let session = state.session as? LlamaModelSession, let model = session.model {
            let format = SmartMessage.Format.chatML
            session.smartContext = zeg_smart_create(model, adapter.path, format.prefix, format.suffix)
        }
    }

    package func unload() { state.unload() }

    package func quick(_ text: String, format: CleanupFormat, style: CleanupStyling, deadline: UInt64) -> EditorReply {
        let final = FinalTranscript(sessionID: DictationSessionID(), text: text)
        let parse = DirectiveParse(source: final, directive: nil, format: format, payloadUTF8Offset: 0)
        let result = state.normalize(
            NormalizationInput(parse: parse), settings: CleanupSettings(styling: style),
            cancellation: S1MiniCancellationToken(), started: .now(), deadline: DispatchTime(uptimeNanoseconds: deadline)
        )
        switch result {
        case .insert(let value): return .insert(value.text)
        case .recover(_, let reason): return .recover(reason)
        case .cancelled: return .recover(.cancelled)
        }
    }

    package func smart(_ text: String, emit: zeg_emit) -> Int32 {
        guard let smartContext else { return 5 }
        let prompt = SmartMessage(format: .chatML, transcript: text)
        return text.withCString { zeg_smart_decode(smartContext, $0, text.utf8.count, prompt.limit, emit) }
    }
}
