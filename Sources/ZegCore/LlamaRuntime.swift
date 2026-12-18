import Darwin
import Foundation
import LlamaLocal
import ZegSmartDecode

private func discardLlamaLog(
    _ level: ggml_log_level,
    _ message: UnsafePointer<CChar>?,
    _ userData: UnsafeMutableRawPointer?
) {
    _ = level
    _ = message
    _ = userData
}

/// Owns llama.cpp's process-global initialization. The global backend is never
/// torn down during normal application lifetime because other model instances
/// may still be using its registries.
public final class LlamaRuntime: @unchecked Sendable {
    public static let shared = LlamaRuntime()

    private init() {
        llama_log_set(discardLlamaLog, nil)
        llama_backend_init()
    }

    public func hasDevice(ofType type: ggml_backend_dev_type) -> Bool {
        device(ofType: type) != nil
    }

    func device(ofType type: ggml_backend_dev_type) -> ggml_backend_dev_t? {
        ggml_backend_dev_by_type(type)
    }
}

public final class S1MiniCancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public init() {}

    public func cancel() {
        lock.withLock { cancelled = true }
    }

    public var isCancelled: Bool {
        lock.withLock { cancelled }
    }
}

struct LlamaGenerationFailure: Error {
    let error: S1MiniError
    let producedTokens: Int
}

private final class LlamaAbortState: @unchecked Sendable {
    private let lock = NSLock()
    private var cancellation: S1MiniCancellationToken?
    private var deadline: DispatchTime = .distantFuture

    func configure(cancellation: S1MiniCancellationToken, deadline: DispatchTime) {
        lock.withLock {
            self.cancellation = cancellation
            self.deadline = deadline
        }
    }

    func shouldAbort() -> Bool {
        lock.withLock {
            cancellation?.isCancelled == true || DispatchTime.now() >= deadline
        }
    }
}

private func llamaAbortCallback(_ rawState: UnsafeMutableRawPointer?) -> Bool {
    guard let rawState else { return false }
    return Unmanaged<LlamaAbortState>.fromOpaque(rawState).takeUnretainedValue().shouldAbort()
}

// Keep the same read-only file for GGUF parsing, mapping and later read
// advice. A running session never has to reopen the app bundle by path.
private final class MetalWeightFile {
    let stream: UnsafeMutablePointer<FILE>
    let length: off_t

    init(_ url: URL) throws {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw S1MiniError.modelLoadFailed }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0, let file = fdopen(fd, "rb") else {
            close(fd)
            throw S1MiniError.invalidModelAsset
        }
        stream = file
        length = info.st_size
    }

    deinit { fclose(stream) }

    func adviseRead(for model: OpaquePointer, checkCancellation: () throws -> Void) throws {
        var budget = off_t(clamping: zeg_weight_read_budget(model))
        guard budget > 0 else { return }
        // In the bundled single-file GGUF the weights follow the metadata.
        // Skip the tokenizer and header. Alignment gaps can only shorten
        // this optional hint, never change the mapping used for inference.
        let start = max(0, length - off_t(clamping: llama_model_size(model)))
        var offset = start - start % off_t(NSPageSize())
        // The kernel can throttle a large request. Stop at block boundaries
        // to keep subsequent reads aligned and check for cancellation.
        let block: off_t = 32 * 1024 * 1024
        while offset < length {
            let count = min(length - offset, block - offset % block)
            guard count <= budget else { break }
            try checkCancellation()
            var hint = radvisory(ra_offset: offset, ra_count: Int32(count))
            guard fcntl(fileno(stream), F_RDADVISE, &hint) == 0 else { break }
            offset += count
            budget -= count
        }
        try checkCancellation()
    }
}

/// A single model/context pair. Every method must execute on the normalizer's
/// dedicated serial queue. Explicit `unload()` is required; deinit performs no
/// llama.cpp or Metal calls.
final class LlamaModelSession: @unchecked Sendable {
    let backend: LlamaBackend
    private(set) var model: OpaquePointer?
    private(set) var context: OpaquePointer?
    private(set) var vocabulary: OpaquePointer?
    var smartContext: OpaquePointer?
    private var weightFile: MetalWeightFile?
    private let abortState = LlamaAbortState()
    // Only the fixed system message and control line may survive a call.
    // These are prefilled by warm-up. Never cache user token IDs or text.
    private var residentPrefix: [llama_token] = []
    private var staticTokens: [String: [llama_token]] = [:]
    private static let draftLimit = 41
    private let useM1Tiles: Bool

    init(modelURL: URL, backend: LlamaBackend, contextTokens: Int = CleanupPolicy.Limits().contextTokens) throws {
        _ = LlamaRuntime.shared
        guard modelURL.isFileURL,
              let values = try? modelURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true,
              values.isSymbolicLink != true else {
            throw S1MiniError.invalidModelAsset
        }

        self.backend = backend
        var modelParameters = llama_model_default_params()
        modelParameters.n_gpu_layers = backend == .metal ? -1 : 0
        modelParameters.check_tensors = true

        var devices: [ggml_backend_dev_t?]
        if backend == .metal {
            guard let metal = LlamaRuntime.shared.device(ofType: GGML_BACKEND_DEVICE_TYPE_GPU) else {
                throw S1MiniError.contextCreationFailed
            }
            useM1Tiles = String(cString: ggml_backend_dev_description(metal)) == "Apple M1"
            devices = [metal, nil]
        } else {
            useM1Tiles = false
            devices = [nil]
        }
        let file = backend == .metal ? try MetalWeightFile(modelURL) : nil
        let loadedModel = devices.withUnsafeMutableBufferPointer { deviceBuffer in
            modelParameters.devices = deviceBuffer.baseAddress
            if let file {
                return llama_model_load_from_file_ptr(file.stream, modelParameters)
            }
            return modelURL.path.withCString {
                llama_model_load_from_file($0, modelParameters)
            }
        }
        guard let loadedModel else { throw S1MiniError.modelLoadFailed }
        model = loadedModel
        weightFile = file

        let abortPointer = Unmanaged.passUnretained(abortState).toOpaque()
        var contextParameters = llama_context_default_params()
        contextParameters.n_ctx = UInt32(contextTokens)
        contextParameters.n_batch = UInt32(min(512, contextTokens))
        contextParameters.n_ubatch = UInt32(min(128, contextTokens))
        contextParameters.n_outputs_max = backend == .metal ? UInt32(Self.draftLimit + 1) : 1
        let processorCount = ProcessInfo.processInfo.activeProcessorCount
        var threadCount = max(2, min(6, processorCount - 2))
        // CPU decoding synchronizes workers on each token. Oversubscribing
        // the performance cores hurt long requests on the M1. Leave affinity
        // to macOS and retain the original limit if topology is unavailable.
        if backend == .cpu {
            var performanceCores: Int32 = 0
            var length = MemoryLayout.size(ofValue: performanceCores)
            if sysctlbyname("hw.perflevel0.physicalcpu", &performanceCores, &length, nil, 0) == 0,
               length == MemoryLayout<Int32>.size, performanceCores > 0 {
                threadCount = min(threadCount, Int(performanceCores))
            }
        }
        contextParameters.n_threads = Int32(threadCount)
        contextParameters.n_threads_batch = Int32(threadCount)
        contextParameters.no_perf = true
        contextParameters.abort_callback = llamaAbortCallback
        contextParameters.abort_callback_data = abortPointer
        if backend == .cpu {
            contextParameters.offload_kqv = false
            contextParameters.op_offload = false
        }

        guard let loadedContext = llama_init_from_model(loadedModel, contextParameters) else {
            llama_model_free(loadedModel)
            model = nil
            throw S1MiniError.contextCreationFailed
        }
        context = loadedContext
        vocabulary = llama_model_get_vocab(loadedModel)
    }

    func unload() {
        if let smartContext {
            zeg_smart_free(smartContext)
            self.smartContext = nil
        }
        residentPrefix = []
        staticTokens.removeAll()
        if let context {
            llama_free(context)
            self.context = nil
            vocabulary = nil
        }
        if let model {
            llama_model_free(model)
            self.model = nil
        }
        weightFile = nil
    }

    func tokenCount(_ text: String, parseSpecial: Bool = false) throws -> Int {
        try tokenize(text, parseSpecial: parseSpecial).count
    }

    func promptTokens(
        input: String,
        styling: CleanupStyling,
        format: CleanupFormat
    ) throws -> [llama_token] {
        try tokenizedRequest(input: input, styling: styling, format: format).prompt
    }

    private func trustedTokens(_ text: String) throws -> [llama_token] {
        if let tokens = staticTokens[text] { return tokens }
        let tokens = try tokenize(text, parseSpecial: true)
        staticTokens[text] = tokens
        return tokens
    }

    private func tokenizedRequest(
        input: String,
        styling: CleanupStyling,
        format: CleanupFormat
    ) throws -> (prompt: [llama_token], source: [llama_token], prefix: [llama_token]) {
        let pieces = S1MiniPrompt.pieces(input: input, styling: styling, format: format)
        let markerTokens = try S1MiniPrompt.trustedMarkers.map { marker -> llama_token in
            let tokens = try trustedTokens(marker)
            guard tokens.count == 1, let token = tokens.first else {
                throw S1MiniError.promptContractViolation
            }
            return token
        }

        var untrusted = try tokenize(pieces.untrustedTranscript, parseSpecial: false)
        if untrusted.contains(where: markerTokens.contains) {
            untrusted = try pieces.untrustedTranscript.unicodeScalars.flatMap {
                try tokenize(String($0), parseSpecial: false)
            }
        }
        guard untrusted.allSatisfy({ !markerTokens.contains($0) }) else {
            throw S1MiniError.promptContractViolation
        }
        let untrustedRoundTrip = try detokenize(untrusted)
        guard untrustedRoundTrip.utf8.elementsEqual(pieces.untrustedTranscript.utf8) else {
            throw S1MiniError.promptContractViolation
        }
        let prefix = try trustedTokens(pieces.trustedPrefix)
        let assistant = try trustedTokens(pieces.trustedAssistantPrefix)
        var assembled = [llama_token]()
        assembled.reserveCapacity(prefix.count + untrusted.count + assistant.count)
        assembled.append(contentsOf: prefix)
        assembled.append(contentsOf: untrusted)
        assembled.append(contentsOf: assistant)

        if !input.contains("<|") {
            let canonical = try tokenize(pieces.canonicalText, parseSpecial: true)
            guard assembled == canonical else { throw S1MiniError.promptContractViolation }
        }
        // Preserve the CPU backend's original prompt batch boundary. Its
        // quantized matrix kernels round differently for different lengths.
        let cached = backend == .cpu ? try trustedTokens(S1MiniPrompt.systemPrefix) : prefix
        return (assembled, untrusted, prefix.starts(with: cached) ? cached : [])
    }

    func trustedPromptTokenCount(styling: CleanupStyling, format: CleanupFormat) throws -> Int {
        let pieces = S1MiniPrompt.pieces(input: "", styling: styling, format: format)
        return try trustedTokens(pieces.trustedPrefix).count
            + trustedTokens(pieces.trustedAssistantPrefix).count
    }

    func generate(
        input: String,
        styling: CleanupStyling,
        format: CleanupFormat,
        maximumNewTokens: Int,
        cancellation: S1MiniCancellationToken,
        deadline: DispatchTime
    ) throws -> CleanupGenerationResult {
        guard let context, let vocabulary else {
            throw LlamaGenerationFailure(error: .contextCreationFailed, producedTokens: 0)
        }
        guard maximumNewTokens > 0 else {
            throw LlamaGenerationFailure(error: .outputTruncated, producedTokens: 0)
        }
        abortState.configure(cancellation: cancellation, deadline: deadline)
        try checkCancellation(cancellation, deadline: deadline, producedTokens: 0)
        let prompt: [llama_token]
        let source: [llama_token]
        let prefix: [llama_token]
        do {
            let request = try tokenizedRequest(input: input, styling: styling, format: format)
            prompt = request.prompt
            prefix = request.prefix
            switch (backend, format) {
            case (.metal, .proseGeneral):
                source = proseProposal(input, tokens: request.source)
            case (.metal, .proseEmail):
                source = emailProposal(input, tokens: request.source)
            default:
                source = request.source
            }
        } catch let error as S1MiniError {
            throw LlamaGenerationFailure(error: error, producedTokens: 0)
        }

        guard prompt.count <= Int(llama_n_ctx(context)) - maximumNewTokens else {
            throw LlamaGenerationFailure(error: .outputTruncated, producedTokens: 0)
        }
        // The OS may reclaim the mapped weights while speech runs. Wait
        // for an actual generation so bypassed text never triggers I/O.
        if let weightFile, let model {
            try weightFile.adviseRead(for: model) {
                try checkCancellation(cancellation, deadline: deadline, producedTokens: 0)
            }
        }
        // Preserve the longest trusted common prefix in the one native KV
        // cache. No serialization or copying to and from a second buffer.
        let memory = llama_get_memory(context)
        let shared = zip(residentPrefix, prefix).prefix { $0 == $1 }.count
        let offset = retainPrefix(shared, context: context) ? shared : 0
        // Propose a short run of the source along with the prompt. Every
        // proposal is verified against the model's actual greedy choice.
        let useDraft = backend == .metal
        // Keep short requests in a single prefill.
        // A list often begins with a bullet. Let S1 start it, then verify
        // runs of copied text as in ordinary prose.
        let draftStart = useDraft && format != .listGeneral
        var draft = source.prefix(draftStart ? min(Self.draftLimit, maximumNewTokens - 1) : 0)
        var winners = [llama_token](repeating: 0, count: useDraft ? Self.draftLimit + 1 : 1)
        let promptStatus = Self.decode(prompt.dropFirst(offset), with: draft, context: context, winners: &winners)
        guard promptStatus == 0 else {
            llama_memory_clear(memory, false)
            residentPrefix = []
            try checkCancellation(cancellation, deadline: deadline, producedTokens: 0)
            throw LlamaGenerationFailure(error: .decodeFailed, producedTokens: 0)
        }

        defer {
            residentPrefix = retainPrefix(prefix.count, context: context) ? prefix : []
        }
        var accepted: [llama_token] = []
        accepted.reserveCapacity(maximumNewTokens)
        func result(complete: Bool) throws -> CleanupGenerationResult {
            do {
                return CleanupGenerationResult(
                    text: try detokenize(accepted),
                    outputTokens: accepted.count,
                    reachedEndOfGeneration: complete
                )
            } catch {
                throw LlamaGenerationFailure(error: .tokenizerFailure, producedTokens: accepted.count)
            }
        }
        // The last prompt token and each proposal return one winner.
        var row = 0
        for _ in 0..<maximumNewTokens {
            let outputTokens = accepted.count
            try checkCancellation(cancellation, deadline: deadline, producedTokens: outputTokens)
            let token = winners[row]
            if llama_vocab_is_eog(vocabulary, token) { return try result(complete: true) }
            accepted.append(token)
            if accepted.count == maximumNewTokens { break }

            if useDraft {
                if row < draft.count {
                    if token == draft[draft.startIndex + row] {
                        row += 1
                        continue
                    }
                    // This and any later proposals are invalid. Trim the KV
                    // cache before decoding the model's actual continuation.
                    let position = Int32(prompt.count + accepted.count - 1)
                    guard llama_memory_seq_rm(llama_get_memory(context), 0, position, -1) else {
                        throw LlamaGenerationFailure(error: .decodeFailed, producedTokens: accepted.count)
                    }
                }
                // On M1 the 9–16 row matrix tile takes about as long as
                // eight vector rows. Only expand after a verified run and
                // when enough real candidates remain to reach the tile.
                let budget = useM1Tiles && row >= 2 ? 15 : 7
                draft = Self.continuation(
                    in: source, after: accepted, verifiedEnd: row > 0 ? draft.startIndex + row : nil,
                    vocabulary: vocabulary, limit: min(budget, maximumNewTokens - accepted.count - 1)
                )
            }
            row = 0
            let status = Self.decode(accepted.suffix(1), with: draft, context: context, winners: &winners)
            guard status == 0 else {
                try checkCancellation(cancellation, deadline: deadline, producedTokens: accepted.count)
                throw LlamaGenerationFailure(error: .decodeFailed, producedTokens: accepted.count)
            }
        }
        return try result(complete: false)
    }

    /// Draft only. A plain sentence often needs just an initial capital
    /// and a final mark. Proposing both avoids a second decode at either
    /// end. The prompt stays verbatim and the model checks every token.
    private func proseProposal(_ text: String, tokens: [llama_token]) -> [llama_token] {
        guard let first = text.first, let last = text.last,
              !text.contains("<") else { return tokens }
        let sentence = first.isLowercase ? first.uppercased() + text.dropFirst() : text
        var proposal = Self.proposeCommas(in: SpokenNumberCanonicalizer.proposeDigits(in: sentence))
        if last.isLetter || last.isNumber {
            let start = text.prefix(while: { $0.isLetter }).lowercased()
            switch start {
            case "what", "why", "where", "which", "who", "how", "when",
                 "can", "could", "should", "would", "do", "did", "does", "is", "are":
                proposal += "?"
            default:
                proposal += "."
            }
        }
        var draft = proposal == text ? tokens : (try? tokenize(proposal, parseSpecial: false)) ?? tokens
        // An immediate repeat often indicates a restart. Skip it only
        // in the draft and only for a complete word. Digits, punctuation
        // and subword repetitions are poor predictors of a restart.
        for i in draft.indices.dropFirst().reversed() where draft[i] == draft[i - 1] {
            guard let word = try? detokenize([draft[i]]), word.first == " ",
                  word.last?.isLetter == true else { continue }
            draft.remove(at: i)
        }
        return draft
    }

    /// A missing comma otherwise invalidates every subsequent proposal.
    /// Predict one at likely clause boundaries, never in the prompt.
    private static func proposeCommas(in text: String) -> String {
        let words = text.split(whereSeparator: \.isWhitespace)
        var result = ""
        var start = text.startIndex
        var clause = 0
        for (i, word) in words.enumerated() {
            if let last = word.last, ".?!,;:".contains(last) { clause = i + 1 }
            guard i - clause >= 4, i + 2 < words.count else { continue }
            switch word {
            case "and", "but":
                let next = words[i + 1].prefix(while: { $0.isLetter })
                let pronoun = ["I", "we", "you", "he", "she", "they", "it", "that"].contains(next)
                let subject = next == "the" && i + 3 < words.count &&
                    ["is", "are", "was", "were", "has", "have", "will"].contains(words[i + 3])
                guard pronoun || subject else { continue }
            case "because":
                guard i - clause >= 10 else { continue }
            default: continue
            }
            let end = words[i - 1].endIndex
            result += text[start..<end] + ","
            start = end
            clause = i + 1
        }
        return start == text.startIndex ? text : result + text[start...]
    }

    // Predict line breaks for an already punctuated greeting and signature.
    // This text only supplies candidate tokens. S1 sees the original input
    // and chooses every output token, including punctuation and whitespace.
    private func emailProposal(_ text: String, tokens: [llama_token]) -> [llama_token] {
        guard !text.contains("<"), let comma = text.range(of: ", "),
              let initial = text[comma.upperBound...].first,
              let greeting = text[..<comma.lowerBound].split(separator: " ").first,
              ["hi", "hello", "hey", "dear"].contains(greeting.lowercased()) else { return tokens }
        let header = text[..<comma.lowerBound]
        var body = initial.uppercased() + text[comma.upperBound...].dropFirst()
        if let stop = body.dropLast().lastIndex(where: { "?!.".contains($0) }),
           let signoff = body[stop...].range(of: ", ", options: .backwards) {
            let tail = body[signoff.upperBound...]
            let name = tail.last == "." ? tail.dropLast() : tail
            let closing = body[body.index(after: stop)..<signoff.lowerBound].trimmingCharacters(in: .whitespaces)
            if !closing.isEmpty, closing.count <= 30, !name.isEmpty, name.count <= 40 {
                body = "\(body[...stop])\n\n\(closing),\n\(name)"
            }
        }
        return (try? tokenize("\(header),\n\n\(body)", parseSpecial: false)) ?? tokens
    }

    /// Cleanup mostly copies the source. Find a matching suffix in this
    /// request alone and propose the following tokens in one Metal batch.
    private static func continuation(
        in source: [llama_token], after output: [llama_token], verifiedEnd: Int?,
        vocabulary: OpaquePointer, limit: Int
    ) -> ArraySlice<llama_token> {
        // The extra winner after a verified run often supplies punctuation
        // or skips a repeated word. Keep the aligned cursor in this request
        // rather than searching from the start for another copy of “the”.
        if let end = verifiedEnd, let token = output.last {
            guard end < source.count else { return [] }
            if source[end] == token { return source[(end + 1)...].prefix(limit) }
            func isMark(_ token: llama_token) -> Bool {
                guard let text = llama_vocab_get_text(vocabulary, token) else { return false }
                switch text[0] {
                case 33, 44, 46, 58, 59, 63: return text[1] == 0 // ! , . : ; ?
                default: return false
                }
            }
            if isMark(token) {
                let start = isMark(source[end]) ? end + 1 : end
                return source[start...].prefix(limit)
            }
            if let next = source[(end + 1)...].prefix(3).firstIndex(of: token) {
                return source[(next + 1)...].prefix(limit)
            }
        }
        for size in stride(from: min(4, output.count, source.count), through: 1, by: -1) {
            let suffix = output.suffix(size)
            for end in size..<source.count where source[(end - size)..<end].elementsEqual(suffix) {
                if size == 1, output.count > 1, source[end...].contains(source[end - 1]) {
                    // A lone repeated word is an ambiguous place to resume.
                    return []
                }
                return source[end...].prefix(limit)
            }
        }
        return []
    }

    private static func decode(
        _ input: ArraySlice<llama_token>, with draft: ArraySlice<llama_token>,
        context: OpaquePointer, winners: inout [llama_token]
    ) -> Int32 {
        guard !input.isEmpty, draft.count < winners.count else { return -1 }
        if draft.isEmpty {
            return input.withUnsafeBufferPointer {
                let batch = llama_batch_get_one(UnsafeMutablePointer(mutating: $0.baseAddress!), Int32($0.count))
                return zeg_decode_greedy(context, batch, &winners, 1)
            }
        }
        let count = input.count + draft.count
        return withUnsafeTemporaryAllocation(of: llama_token.self, capacity: count) { buffer in
            _ = buffer.initialize(from: input)
            _ = UnsafeMutableBufferPointer(rebasing: buffer[input.count...]).initialize(from: draft)
            return withUnsafeTemporaryAllocation(of: Int8.self, capacity: count) { flags in
                flags.baseAddress!.initialize(repeating: 0, count: input.count - 1)
                flags.baseAddress!.advanced(by: input.count - 1).initialize(repeating: 1, count: draft.count + 1)
                var batch = llama_batch_get_one(buffer.baseAddress!, Int32(count))
                batch.logits = flags.baseAddress
                return zeg_decode_greedy(context, batch, &winners, UInt32(draft.count + 1))
            }
        }
    }

    func warmUp(cancellation: S1MiniCancellationToken, deadline: DispatchTime) throws {
        try checkCancellation(cancellation, deadline: deadline, producedTokens: 0)
        abortState.configure(cancellation: cancellation, deadline: deadline)
        if backend == .cpu, let context, residentPrefix.isEmpty {
            let prefix = try trustedTokens(S1MiniPrompt.systemPrefix)
            var winner: [llama_token] = [0]
            if !prefix.isEmpty, prefix.count < llama_n_ctx(context),
               Self.decode(prefix[...], with: [], context: context, winners: &winner) == 0 {
                residentPrefix = prefix
            }
        }
        let result = try generate(
            input: "This is, um, a fixed warm-up transcript.",
            styling: .semiFormal,
            format: .proseGeneral,
            maximumNewTokens: 2,
            cancellation: cancellation,
            deadline: deadline
        )
        guard result.outputTokens >= 2 else { throw S1MiniError.decodeFailed }
    }

    private func retainPrefix(_ count: Int, context: OpaquePointer) -> Bool {
        let memory = llama_get_memory(context)
        guard count > 0,
              llama_memory_seq_rm(memory, 0, Int32(count), -1),
              llama_memory_seq_pos_min(memory, 0) == 0,
              llama_memory_seq_pos_max(memory, 0) == count - 1 else {
            llama_memory_clear(memory, false)
            return false
        }
        return true
    }

    private func tokenize(_ text: String, parseSpecial: Bool) throws -> [llama_token] {
        guard let vocabulary else { throw S1MiniError.tokenizerFailure }
        let utf8Count = text.utf8.count
        if utf8Count == 0 { return [] }
        // Byte-level BPE normally fits in one slot per UTF-8 byte. Keep
        // the tokenizer's requested-size retry for any expanding input.
        var capacity = utf8Count
        for _ in 0..<2 {
            guard capacity <= Int(Int32.max) else { throw S1MiniError.tokenizerFailure }
            var count: Int32 = 0
            let tokens = [llama_token](unsafeUninitializedCapacity: capacity) { buffer, initialized in
                count = text.withCString {
                    llama_tokenize(vocabulary, $0, Int32(utf8Count), buffer.baseAddress,
                                   Int32(buffer.count), false, parseSpecial)
                }
                initialized = max(0, Int(count))
            }
            if count >= 0 { return tokens }
            capacity = -Int(count)
        }
        throw S1MiniError.tokenizerFailure
    }

    /// Tokens can split one UTF-8 scalar. Validate the entire sequence
    /// once, without building a separate String for every subword.
    private func detokenize(_ tokens: [llama_token]) throws -> String {
        guard let vocabulary else { throw S1MiniError.tokenizerFailure }
        if tokens.isEmpty { return "" }
        var capacity = max(64, tokens.count * 5)
        for _ in 0..<2 {
            guard capacity <= Int(Int32.max) else { throw S1MiniError.tokenizerFailure }
            let value: String? = try withUnsafeTemporaryAllocation(of: CChar.self, capacity: capacity) { buffer in
                let count = llama_detokenize(vocabulary, tokens, Int32(tokens.count), buffer.baseAddress,
                                             Int32(buffer.count), false, true)
                if count < 0 {
                    capacity = -Int(count)
                    return nil
                }
                let bytes = UnsafeRawBufferPointer(start: buffer.baseAddress, count: Int(count))
                guard let string = String(bytes: bytes, encoding: .utf8) else { throw S1MiniError.tokenizerFailure }
                return string
            }
            if let value { return value }
        }
        throw S1MiniError.tokenizerFailure
    }

    private func checkCancellation(
        _ cancellation: S1MiniCancellationToken,
        deadline: DispatchTime,
        producedTokens: Int
    ) throws {
        if cancellation.isCancelled {
            throw LlamaGenerationFailure(error: .cancelled, producedTokens: producedTokens)
        }
        if DispatchTime.now() >= deadline {
            throw LlamaGenerationFailure(error: .deadlineExceeded, producedTokens: producedTokens)
        }
    }
}
