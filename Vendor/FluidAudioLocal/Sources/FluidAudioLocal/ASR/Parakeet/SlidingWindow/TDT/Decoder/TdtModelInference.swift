// Derived from FluidAudio 0.15.5 at revision
// 19600a485baa4998812e4654b70d2bab8f2c9949, licensed under Apache-2.0.
// Modified for Zeg on 2026-12-17 to use shared token graphs and dense reusable outputs.
import Accelerate
@preconcurrency import CoreML
import Foundation

/// Model inference operations for TDT decoding.
///
/// Encapsulates execution of decoder LSTM, joint network, and decoder projection normalization.
/// These operations are separated from the main decoding loop to improve testability and clarity.
internal struct TdtModelInference: Sendable {
    private let predictionOptions: MLPredictionOptions
    // Reuse the joint network's native FP16 scores. Only an explicit
    // language filter that rejects the winner needs alternatives.
    private let scores = try? MLMultiArray(
        shape: [1, 1, 1, NSNumber(value: AsrModelVersion.blankId + 1)], dataType: .float16)

    init() {
        self.predictionOptions = AsrModels.optimizedPredictionOptions()
    }

    /// Execute decoder LSTM with state caching.
    ///
    /// - Parameters:
    ///   - token: Token ID to decode
    ///   - state: Current decoder LSTM state
    ///   - model: Decoder token graph
    ///   - targetArray: Pre-allocated array for token input
    ///   - targetLengthArray: Pre-allocated array for length (always 1)
    ///
    ///   - projection: Dense output shared with the joint graph
    /// - Returns: Tuple of (projection, updated state)
    func runDecoder(
        token: Int,
        state: TdtDecoderState,
        model: TokenModel,
        targetArray: MLMultiArray,
        targetLengthArray: MLMultiArray,
        projection: MLMultiArray,
        prefix: inout TdtPredictorPrefix?,
        position: Int
    ) throws -> (output: MLMultiArray, newState: TdtDecoderState) {
        // A hit is valid only after every preceding token (including SOS)
        // has matched. At the first change discard the entire suffix.
        let remember = prefix != nil && position < TdtPredictorPrefix.limit
        if remember, let count = prefix?.steps.count, position < count {
            if let step = prefix?.steps[position], step.token == token {
                var next = state
                next.hiddenState = step.hidden
                next.cellState = step.cell
                next.predictorOutput = step.projection
                return (step.projection, next)
            }
            prefix?.steps.removeSubrange(position...)
        }

        targetArray.dataPointer.storeBytes(of: Int32(token), as: Int32.self)
        let hidden = try state.spareHidden ?? MLMultiArray(shape: state.hiddenState.shape, dataType: .float32)
        let cell = try state.spareCell ?? MLMultiArray(shape: state.cellState.shape, dataType: .float32)
        var next = state
        // Never rotate an immutable prefix buffer into a writable slot.
        let canRotate = prefix == nil || position > TdtPredictorPrefix.limit
        next.spareHidden = canRotate ? state.hiddenState : nil
        next.spareCell = canRotate ? state.cellState : nil
        if model.usesAccelerate {
            let output = remember ? try MLMultiArray(shape: projection.shape, dataType: .float32) : projection
            if model.execute([targetArray, targetLengthArray, state.hiddenState, state.cellState,
                              output, hidden, cell]) {
                next.hiddenState = hidden
                next.cellState = cell
                next.predictorOutput = output
                if remember {
                    prefix?.steps.append(.init(token: token, hidden: hidden, cell: cell, projection: output))
                }
                return (output, next)
            }
        }

        prefix = nil
        let input = try MLDictionaryFeatureProvider(dictionary: [
            "targets": MLFeatureValue(multiArray: targetArray),
            "target_length": MLFeatureValue(multiArray: targetLengthArray),
            "h_in": MLFeatureValue(multiArray: state.hiddenState),
            "c_in": MLFeatureValue(multiArray: state.cellState),
        ])

        // Reuse decoder state output buffers to avoid CoreML allocating new ones
        // Note: outputBackings expects raw backing objects (MLMultiArray / CVPixelBuffer)
        predictionOptions.outputBackings = [
            "h_out": hidden,
            "c_out": cell,
        ]

        let output = try model.coreML().prediction(
            from: input,
            options: predictionOptions
        )

        next.update(from: output)

        return (try extractFeatureValue(
            from: output, key: "decoder", errorMessage: "Invalid decoder output"), next)
    }

    /// Execute the joint network with reusable input and output buffers.
    ///
    /// - Parameters:
    ///   - encoderFrames: View into encoder output tensor
    ///   - timeIndex: Frame index to process
    ///   - model: Joint token graph
    ///   - encoderDestPtr: Pointer for encoder frame copy
    ///   - encoderDestStride: Stride for encoder copy
    ///   - inputProvider: Reusable feature provider
    ///   - tokenIdBacking: Pre-allocated output for token ID
    ///   - tokenProbBacking: Pre-allocated output for probability
    ///   - durationBacking: Pre-allocated output for duration
    ///   - needsTopK: Inspect candidates only when the winning token needs language filtering.
    /// - Returns: Joint decision (token, probability, duration bin)
    func runJointPrepared(
        encoderFrames: EncoderFrameView,
        timeIndex: Int,
        model: TokenModel,
        encoderDestPtr: UnsafeMutablePointer<Float>,
        encoderDestStride: Int,
        inputProvider: ReusableJointInputProvider,
        tokenIdBacking: MLMultiArray,
        tokenProbBacking: MLMultiArray,
        durationBacking: MLMultiArray,
        needsTopK: (Int) -> Bool
    ) throws -> TdtJointDecision {

        let row = try encoderFrames.contiguousFrame(at: timeIndex)
        defer { withExtendedLifetime(encoderFrames) {} }
        if row == nil {
            try encoderFrames.copyFrame(at: timeIndex, into: encoderDestPtr, destinationStride: encoderDestStride)
        }
        if let scores,
           model.execute([inputProvider.encoderStep, inputProvider.decoderStep, tokenIdBacking, tokenProbBacking,
                          durationBacking, scores], encoderFrame: row) {
            let token = Int(tokenIdBacking.dataPointer.load(as: Int32.self))
            let candidates = needsTopK(token) ? try rankedCandidates(scores) : nil
            return TdtJointDecision(
                token: token,
                probability: tokenProbBacking.dataPointer.load(as: Float.self),
                durationBin: Int(durationBacking.dataPointer.load(as: Int32.self)),
                topKIds: candidates?.ids,
                topKLogits: candidates?.logits
            )
        }

        // The Core ML provider owns its inputs and needs the actual row.
        if row != nil {
            try encoderFrames.copyFrame(at: timeIndex, into: encoderDestPtr, destinationStride: encoderDestStride)
        }
        predictionOptions.outputBackings = [
            "token_id": tokenIdBacking,
            "token_prob": tokenProbBacking,
            "duration": durationBacking,
        ]
        if let scores { predictionOptions.outputBackings["scores"] = scores }

        // Execute joint network using the reusable provider
        let output = try model.coreML().prediction(
            from: inputProvider,
            options: predictionOptions
        )

        let tokenIdArray = try extractFeatureValue(
            from: output, key: "token_id", errorMessage: "Joint decision output missing token_id")
        let tokenProbArray = try extractFeatureValue(
            from: output, key: "token_prob", errorMessage: "Joint decision output missing token_prob")
        let durationArray = try extractFeatureValue(
            from: output, key: "duration", errorMessage: "Joint decision output missing duration")

        guard tokenIdArray.count == 1,
            tokenProbArray.count == 1,
            durationArray.count == 1
        else {
            throw ASRError.processingFailed("Joint decision returned unexpected tensor shapes")
        }

        let tokenPointer = tokenIdArray.dataPointer.bindMemory(to: Int32.self, capacity: tokenIdArray.count)
        let token = Int(tokenPointer[0])
        let probPointer = tokenProbArray.dataPointer.bindMemory(to: Float.self, capacity: tokenProbArray.count)
        let probability = probPointer[0]
        let durationPointer = durationArray.dataPointer.bindMemory(to: Int32.self, capacity: durationArray.count)
        let durationBin = Int(durationPointer[0])

        let candidates = needsTopK(token)
            ? try rankedCandidates(extractFeatureValue(
                from: output, key: "scores", errorMessage: "Joint decision output missing scores"))
            : nil
        return TdtJointDecision(
            token: token,
            probability: probability,
            durationBin: durationBin,
            topKIds: candidates?.ids,
            topKLogits: candidates?.logits
        )
    }

    /// Normalize decoder projection into [1, hiddenSize, 1] layout via BLAS copy.
    ///
    /// CoreML decoder outputs can have varying layouts ([1, 1, 640] or [1, 640, 1]).
    /// This function normalizes to the joint network's expected input format using
    /// efficient BLAS operations to handle arbitrary strides.
    ///
    /// - Parameters:
    ///   - projection: Decoder output projection (any 3D layout with hiddenSize dimension)
    ///   - destination: Optional pre-allocated destination array (for hot path)
    ///
    /// - Returns: Normalized array in [1, hiddenSize, 1] format
    @discardableResult
    func normalizeDecoderProjection(
        _ projection: MLMultiArray,
        into destination: MLMultiArray
    ) throws -> MLMultiArray {
        if projection === destination { return projection }
        let hiddenSize = ASRConstants.decoderHiddenSize
        let shape = projection.shape.map { $0.intValue }

        guard shape.count == 3 else {
            throw ASRError.processingFailed("Invalid decoder projection rank: \(shape)")
        }
        guard shape[0] == 1 else {
            throw ASRError.processingFailed("Unsupported decoder batch dimension: \(shape[0])")
        }
        guard projection.dataType == .float32 else {
            throw ASRError.processingFailed("Unsupported decoder projection type: \(projection.dataType)")
        }

        if shape[1] == hiddenSize, shape[2] == 1, projection.strides[1] == 1 {
            return projection
        }

        let hiddenAxis: Int
        if shape[2] == hiddenSize {
            hiddenAxis = 2
        } else if shape[1] == hiddenSize {
            hiddenAxis = 1
        } else {
            throw ASRError.processingFailed("Decoder projection hidden size mismatch: \(shape)")
        }

        let timeAxis = (0...2).first { $0 != hiddenAxis && $0 != 0 } ?? 1
        guard shape[timeAxis] == 1 else {
            throw ASRError.processingFailed("Decoder projection time axis must be 1: \(shape)")
        }

        guard destination.dataType == .float32, destination.shape == [1, NSNumber(value: hiddenSize), 1] else {
            throw ASRError.processingFailed("Prepared decoder projection shape mismatch")
        }

        let strides = projection.strides.map { $0.intValue }
        let hiddenStride = strides[hiddenAxis]

        let dataPointer = projection.dataPointer.bindMemory(to: Float.self, capacity: projection.count)
        let destPtr = destination.dataPointer.bindMemory(to: Float.self, capacity: hiddenSize)
        let destHiddenStride = destination.strides[1].intValue
        guard hiddenStride > 0, destHiddenStride > 0 else {
            throw ASRError.processingFailed("Invalid decoder projection stride")
        }
        vDSP_mmov(dataPointer, destPtr, 1, vDSP_Length(hiddenSize),
                  vDSP_Length(hiddenStride), vDSP_Length(destHiddenStride))

        return destination
    }

    /// Extract MLMultiArray feature value with error handling.
    private func extractFeatureValue(
        from output: MLFeatureProvider, key: String, errorMessage: String
    ) throws
        -> MLMultiArray
    {
        guard let value = output.featureValue(for: key)?.multiArrayValue else {
            throw ASRError.processingFailed(errorMessage)
        }
        return value
    }

    /// Match the original 64-way script filter without a second copy of
    /// the joint model or a conversion of the entire vocabulary to Float.
    private func rankedCandidates(_ scores: MLMultiArray) throws -> (ids: [Int], logits: [Float]) {
        let k = 64
        guard scores.dataType == .float16, scores.count == AsrModelVersion.blankId + 1,
              scores.shape.last?.intValue == scores.count, scores.strides.last?.intValue == 1
        else { throw ASRError.processingFailed("Invalid joint score vector") }

        defer { withExtendedLifetime(scores) {} }
        var input = BNNSNDArrayDescriptor(dataType: .float16, shape: .vector(scores.count))
        input.data = scores.dataPointer
        return try withUnsafeTemporaryAllocation(of: Float16.self, capacity: k) { values in
            try withUnsafeTemporaryAllocation(of: Int32.self, capacity: k) { indices in
                var output = BNNSNDArrayDescriptor(dataType: .float16, shape: .vector(k))
                var ids = BNNSNDArrayDescriptor(dataType: .int32, shape: .vector(k))
                output.data = values.baseAddress.map(UnsafeMutableRawPointer.init)
                ids.data = indices.baseAddress.map(UnsafeMutableRawPointer.init)
                guard BNNSDirectApplyTopK(k, 0, 1, &input, 0, &output, 0, &ids, 0, nil) == 0 else {
                    throw ASRError.processingFailed("Could not rank joint scores")
                }
                return (indices.map(Int.init), values.map(Float.init))
            }
        }
    }
}
