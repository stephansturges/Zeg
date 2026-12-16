// Derived from FluidAudio 0.15.5 at revision
// 19600a485baa4998812e4654b70d2bab8f2c9949, licensed under Apache-2.0.
// Modified for Zeg on 2026-12-16 to use shared token graphs and dense reusable outputs.
import Accelerate
@preconcurrency import CoreML
import Foundation

/// Model inference operations for TDT decoding.
///
/// Encapsulates execution of decoder LSTM, joint network, and decoder projection normalization.
/// These operations are separated from the main decoding loop to improve testability and clarity.
internal struct TdtModelInference: Sendable {
    private let predictionOptions: MLPredictionOptions
    // Both bundled joint graphs return 64 candidates, even when script
    // filtering is off. Only materialize Swift arrays for a filtering caller.
    private let topIDs = try? MLMultiArray(shape: [1, 1, 1, 64], dataType: .int32)
    private let topLogits = try? MLMultiArray(shape: [1, 1, 1, 64], dataType: .float32)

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
        if let topIDs, let topLogits,
           model.execute([inputProvider.encoderStep, inputProvider.decoderStep, tokenIdBacking, tokenProbBacking,
                          durationBacking, topIDs, topLogits], encoderFrame: row) {
            let token = Int(tokenIdBacking.dataPointer.load(as: Int32.self))
            let candidates = needsTopK(token)
            return TdtJointDecision(
                token: token,
                probability: tokenProbBacking.dataPointer.load(as: Float.self),
                durationBin: Int(durationBacking.dataPointer.load(as: Int32.self)),
                topKIds: candidates ? UnsafeBufferPointer(
                    start: topIDs.dataPointer.assumingMemoryBound(to: Int32.self), count: topIDs.count
                ).map(Int.init) : nil,
                topKLogits: candidates ? Array(UnsafeBufferPointer(
                    start: topLogits.dataPointer.assumingMemoryBound(to: Float.self), count: topLogits.count
                )) : nil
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

        // Extract top-K outputs only when the caller requested them. Skipping
        // this in the common (non-filtering) path saves K-length Swift array
        // allocations per decoded step.
        var topKIds: [Int]? = nil
        var topKLogits: [Float]? = nil
        if needsTopK(token) {
            topKIds = try extractInt32Array(from: output, key: "top_k_ids")
            topKLogits = try extractFloat32Array(from: output, key: "top_k_logits")

            // Enforce that top-K outputs are present as a pair with matching
            // lengths. This catches export-schema drift (e.g. only one of the
            // two keys exposed, or K sizes diverging) before the consumer has
            // to defend against it.
            switch (topKIds, topKLogits) {
            case (nil, nil):
                break
            case (let ids?, let logits?):
                guard ids.count == logits.count else {
                    throw ASRError.processingFailed(
                        "Joint decision top-K length mismatch: \(ids.count) vs \(logits.count)")
                }
            default:
                throw ASRError.processingFailed(
                    "Joint decision top-K outputs must be present as a pair (top_k_ids + top_k_logits)")
            }
        }

        return TdtJointDecision(
            token: token,
            probability: probability,
            durationBin: durationBin,
            topKIds: topKIds,
            topKLogits: topKLogits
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

    /// Read a 1D Int32 feature into an `[Int]`, or `nil` if the feature is absent.
    /// Validates dtype; the 1D contiguous-layout assumption matches the scalar
    /// extraction paths above (CoreML 1D outputs are row-major contiguous).
    private func extractInt32Array(from output: MLFeatureProvider, key: String) throws -> [Int]? {
        guard let array = output.featureValue(for: key)?.multiArrayValue else { return nil }
        guard array.dataType == .int32 else {
            throw ASRError.processingFailed("Expected Int32 for \(key), got \(array.dataType.rawValue)")
        }
        let count = array.count
        let pointer = array.dataPointer.bindMemory(to: Int32.self, capacity: count)
        return (0..<count).map { Int(pointer[$0]) }
    }

    /// Read a 1D Float32 feature into a `[Float]`, or `nil` if the feature is absent.
    private func extractFloat32Array(from output: MLFeatureProvider, key: String) throws -> [Float]? {
        guard let array = output.featureValue(for: key)?.multiArrayValue else { return nil }
        guard array.dataType == .float32 else {
            throw ASRError.processingFailed("Expected Float32 for \(key), got \(array.dataType.rawValue)")
        }
        let count = array.count
        let pointer = array.dataPointer.bindMemory(to: Float.self, capacity: count)
        return (0..<count).map { pointer[$0] }
    }
}
