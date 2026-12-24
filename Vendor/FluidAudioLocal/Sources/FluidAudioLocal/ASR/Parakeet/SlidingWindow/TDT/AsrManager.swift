// Derived from FluidAudio 0.15.5 at revision
// 19600a485baa4998812e4654b70d2bab8f2c9949, licensed under Apache-2.0.
// Modified for Zeg: 2026-08-10. Removed AVAudioPCMBuffer, file-URL, and
// disk-backed transcription APIs; retained only in-memory Float samples.

// Modified for Zeg on 2026-12-16 to share TranscribePsy2 graphs, reuse the FFT
// plan per worker and make result timing records optional.
@preconcurrency import CoreML
import Foundation

public actor AsrManager {

    internal let logger = AppLogger(category: "ASR")
    internal let config: ASRConfig
    internal let includeTokenTimings: Bool

    internal var asrModels: AsrModels?
    internal var melBank: LogMel?
    internal var reusableMel: [Int: MLMultiArray] = [:]
    internal var previewEncoder: MLModel?
    private var previewLoad: Task<Void, Never>?

    public var isPreviewEncoderReady: Bool { previewEncoder != nil }

    deinit { previewLoad?.cancel() }

    /// The full graph serves previews immediately. Compile and warm the shorter
    /// graph off this actor, without retaining an engine being switched out.
    public func configurePreview(at url: URL?) {
        guard let url else {
            previewLoad?.cancel()
            previewLoad = nil
            previewEncoder = nil
            reusableMel[LogMel.previewCapacity] = nil
            return
        }
        guard previewLoad == nil, let version = modelVersion else { return }
        previewLoad = Task.detached(priority: .utility) { [weak self] in
            do {
                try Task.checkCancellation()
                let config = MLModelConfiguration()
                config.computeUnits = .cpuAndNeuralEngine
                let model = try await MLModel.load(contentsOf: url, configuration: config)
                try Task.checkCancellation()
                let shape = [1, LogMel.channels, LogMel.previewCapacity].map(NSNumber.init(value:))
                guard model.modelDescription.inputDescriptionsByName["mel"]?.multiArrayConstraint?.shape == shape
                else { throw ASRError.modelLoadFailed }
                let mel = try MLMultiArray(shape: shape, dataType: .float32)
                memset(mel.dataPointer, 0, mel.count * MemoryLayout<Float>.stride)
                let length = try MLMultiArray(shape: [1], dataType: .int32)
                length[0] = 32
                let input = try MLDictionaryFeatureProvider(dictionary: ["mel": mel, "mel_length": length])
                let output = try await model.prediction(from: input)
                guard output.featureValue(for: "encoder_length")?.multiArrayValue?[0].intValue == 4,
                      output.featureValue(for: "encoder")?.multiArrayValue?.shape.map({ $0.intValue })
                        == [1, LogMel.previewCapacity / ASRConstants.encoderSubsampling, version.encoderHiddenSize]
                else { throw ASRError.modelLoadFailed }
                await self?.finishPreviewLoad(model)
            } catch {
                await self?.finishPreviewLoad(nil)
            }
        }
    }

    private func finishPreviewLoad(_ model: MLModel?) {
        guard !Task.isCancelled, asrModels != nil else { return }
        previewEncoder = model
        if model == nil { logger.info("Using full encoder for live previews") }
    }

    internal let progressEmitter = ProgressEmitter()

    /// Number of decoder layers for the current model.
    public var decoderLayerCount: Int {
        asrModels?.version.decoderLayers ?? 2
    }

    internal var modelVersion: AsrModelVersion? {
        asrModels?.version
    }

    internal var parallelChunkConcurrency: Int {
        config.parallelChunkConcurrency
    }

    /// Issue #594: opt-out flag exposed to `ChunkProcessor`. When `false`,
    /// disables PR #264's 80ms mel-context prepend so v3 multilingual
    /// long-form audio can use the no-mel boundary warmup path.
    internal var melChunkContext: Bool {
        config.melChunkContext
    }

    /// Opt-in dual-decode arbitration flag exposed to `ChunkProcessor`.
    /// Only active alongside `melChunkContext == false` on v3.
    internal var dualDecodeArbitration: Bool {
        config.dualDecodeArbitration
    }

    /// Cached vocabulary loaded once during initialization
    internal var vocabulary: [Int: String] = [:] {
        didSet { mergeTables = nil }
    }
    private var mergeTables: (safe: Set<Int>?, variants: [Int: Int]?)?

    internal func chunkMergeTables() -> (safe: Set<Int>?, variants: [Int: Int]?) {
        if let mergeTables { return mergeTables }
        let tables = (ChunkProcessor.spliceSafeTokenIds(vocabulary: vocabulary),
                      ChunkProcessor.caseVariantCanonicalIds(vocabulary: vocabulary))
        mergeTables = tables
        return tables
    }
    #if DEBUG
    // Test-only setter
    internal func setVocabularyForTesting(_ vocab: [Int: String]) {
        vocabulary = vocab
    }
    #endif

    // Cached prediction options for reuse
    internal lazy var predictionOptions: MLPredictionOptions = {
        AsrModels.optimizedPredictionOptions()
    }()

    public init(models: AsrModels, includeTokenTimings: Bool = true) {
        self.includeTokenTimings = includeTokenTimings
        self.config = ASRConfig(
            tdtConfig: TdtConfig(blankId: AsrModelVersion.blankId),
            encoderHiddenSize: models.version.encoderHiddenSize,
            streamingEnabled: false,
            melChunkContext: false
        )
        self.asrModels = models
        self.vocabulary = models.vocabulary
    }

    internal func makeWorkerClone() -> AsrManager? {
        asrModels.map { AsrManager(models: $0, includeTokenTimings: includeTokenTimings) }
    }

    /// Returns the current transcription progress stream for offline long audio (>240,000 samples / ~15s).
    /// Only one session is supported at a time.
    public var transcriptionProgressStream: AsyncThrowingStream<Double, Error> {
        get async {
            await progressEmitter.ensureSession()
        }
    }

    public var isAvailable: Bool { asrModels != nil }

    public func reset() {
        reusableMel.removeAll()
    }

    public func cleanup() {
        asrModels = nil
        vocabulary = [:]
        melBank = nil
        configurePreview(at: nil)
        reset()
        logger.info("AsrManager resources cleaned up")
    }

    internal func tdtDecodeWithTimings(
        encoderOutput: MLMultiArray,
        encoderSequenceLength: Int,
        actualAudioFrames: Int,
        decoderState: inout TdtDecoderState,
        contextFrameAdjustment: Int = 0,
        isLastChunk: Bool = false,
        globalFrameOffset: Int = 0,
        language: Language? = nil,
        emitTokensAfterGlobalFrame: Int? = nil,
        initialTimeIndexOverride: Int? = nil
    ) async throws -> TdtHypothesis {
        guard let models = asrModels else { throw ASRError.notInitialized }
        let decoder = TdtDecoderV3(config: config)
        return try await decoder.decodeWithTimings(
            encoderOutput: encoderOutput,
            encoderSequenceLength: encoderSequenceLength,
            actualAudioFrames: actualAudioFrames,
            decoderModel: models.decoder,
            jointModel: models.joint,
            decoderState: &decoderState,
            contextFrameAdjustment: contextFrameAdjustment,
            isLastChunk: isLastChunk,
            globalFrameOffset: globalFrameOffset,
            language: language,
            vocabulary: vocabulary,
            emitTokensAfterGlobalFrame: emitTokensAfterGlobalFrame,
            initialTimeIndexOverride: initialTimeIndexOverride
        )
    }

    /// Transcribe audio from raw float samples.
    ///
    /// Performs speech-to-text transcription on raw audio samples at 16kHz.
    ///
    /// - Parameters:
    ///   - audioSamples: Array of 16-bit audio samples at 16kHz
    ///   - decoderState: The TDT decoder state to use and update during transcription
    ///   - language: Optional language hint for script-aware token filtering.
    ///     When set, top-K tokens that don't match the language's script are skipped
    ///     in favor of matching candidates.
    /// - Note: Progress stream is emitted only when `audioSamples.count > ASRConstants.maxModelSamples` (~15s).
    ///         Use `transcriptionProgressStream` before calling this method to observe progress.
    /// - Returns: The text, confidence and, when requested, token timings.
    /// - Throws: ASRError if transcription fails or models are not initialized
    public func transcribe(
        _ audioSamples: [Float],
        decoderState: inout TdtDecoderState,
        language: Language? = nil,
        prepared: PreparedWindows? = nil,
        preview: Bool = false
    ) async throws -> ASRResult {
        let shouldEmitProgress = audioSamples.count > ASRConstants.maxModelSamples
        if shouldEmitProgress {
            _ = await progressEmitter.ensureSession()
        }
        do {
            let result = try await transcribeWithState(
                audioSamples, decoderState: &decoderState, language: language,
                prepared: prepared, preview: preview)

            if shouldEmitProgress {
                await progressEmitter.finishSession()
            }

            return result
        } catch {
            if shouldEmitProgress {
                await progressEmitter.failSession(error)
            }
            throw error
        }
    }

    nonisolated internal func normalizedTimingToken(_ token: String) -> String {
        token.replacingOccurrences(of: ASRConstants.sentencePieceWordBoundary, with: " ")
    }

    /// Decode token IDs to text using SentencePiece conventions.
    internal func convertTokensToText(_ tokenIds: [Int]) -> String {
        guard !tokenIds.isEmpty else { return "" }

        var text = ""
        text.reserveCapacity(tokenIds.count * 4)
        for id in tokenIds {
            if let piece = vocabulary[id] { text.append(piece) }
        }
        return text
            .replacingOccurrences(of: ASRConstants.sentencePieceWordBoundary, with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    nonisolated internal func extractFeatureValue(
        from provider: MLFeatureProvider, key: String, errorMessage: String
    ) throws -> MLMultiArray {
        guard let value = provider.featureValue(for: key)?.multiArrayValue else {
            throw ASRError.processingFailed(errorMessage)
        }
        return value
    }

    nonisolated internal func extractFeatureValues(
        from provider: MLFeatureProvider, keys: [(key: String, errorSuffix: String)]
    ) throws -> [String: MLMultiArray] {
        var results: [String: MLMultiArray] = [:]
        for (key, errorSuffix) in keys {
            results[key] = try extractFeatureValue(
                from: provider, key: key, errorMessage: "Invalid \(errorSuffix)")
        }
        return results
    }
}
