// Derived from FluidAudio 0.15.5 (19600a485baa4998812e4654b70d2bab8f2c9949), Apache-2.0.
// Modified for Zeg on 2026-12-16 to pass slices and lengths without padded copies.

@preconcurrency import CoreML
import Foundation

extension AsrManager {

    internal func executeMLInferenceWithTimings(
        _ samples: ArraySlice<Float>,
        originalLength: Int,
        actualAudioFrames: Int? = nil,
        decoderState: inout TdtDecoderState,
        contextFrameAdjustment: Int = 0,
        isLastChunk: Bool = false,
        preview: Bool = false,
        globalFrameOffset: Int = 0,
        language: Language? = nil,
        emitTokensAfterGlobalFrame: Int? = nil,
        initialTimeIndexOverride: Int? = nil
    ) async throws -> (hypothesis: TdtHypothesis, encoderSequenceLength: Int) {

        guard let encoder = asrModels?.encoder else { throw ASRError.notInitialized }
        guard AudioActivity.hasDynamics(samples) else {
            return (TdtHypothesis(decState: decoderState), ASRConstants.calculateEncoderFrames(from: originalLength))
        }
        let (rawEncoderOutput, encoderSequenceLength) = try await encode(
            samples, length: originalLength, full: encoder, preview: preview)

        // Calculate actual audio frames if not provided using shared constants
        let actualFrames =
            actualAudioFrames ?? ASRConstants.calculateEncoderFrames(from: originalLength)

        let hypothesis = try await tdtDecodeWithTimings(
            encoderOutput: rawEncoderOutput,
            encoderSequenceLength: encoderSequenceLength,
            actualAudioFrames: actualFrames,
            decoderState: &decoderState,
            contextFrameAdjustment: contextFrameAdjustment,
            isLastChunk: isLastChunk,
            globalFrameOffset: globalFrameOffset,
            language: language,
            emitTokensAfterGlobalFrame: emitTokensAfterGlobalFrame,
            initialTimeIndexOverride: initialTimeIndexOverride
        )

        if !hypothesis.isEmpty,
           calculateConfidence(tokenCount: hypothesis.ySequence.count, isEmpty: false,
                               tokenConfidences: hypothesis.tokenConfidences) < 0.86,
           !AudioActivity.hasVoicing(samples) {
            return (TdtHypothesis(decState: decoderState), encoderSequenceLength)
        }
        return (hypothesis, encoderSequenceLength)
    }

    // Only the live, in-range window may use the short graph. Decide before
    // touching decoder state so a failed prediction can be retried exactly once.
    private func encode(
        _ samples: ArraySlice<Float>, length: Int, full: MLModel, preview: Bool
    ) async throws -> (MLMultiArray, Int) {
        if preview, length <= LogMel.previewSamples, let short = previewEncoder {
            do {
                return try await predict(samples, originalLength: length, encoder: short, capacity: LogMel.previewCapacity)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                if previewEncoder === short {
                    previewEncoder = nil
                    reusableMel[LogMel.previewCapacity] = nil
                    logger.info("Falling back to full encoder for live previews")
                }
            }
        }
        return try await predict(samples, originalLength: length, encoder: full, capacity: LogMel.capacity)
    }

    private func predict(
        _ samples: ArraySlice<Float>, originalLength: Int, encoder: MLModel, capacity: Int
    ) async throws -> (MLMultiArray, Int) {
        let transform = try melBank ?? LogMel()
        melBank = transform

        // Lease a dense feature buffer until the asynchronous prediction returns.
        // Another call entering this actor must never mutate an in-flight input.
        // The encoder expects a dense row of the selected width. Tile alignment inserts
        // padding after every row, scrambling all but the first mel band.
        let mel = try reusableMel.removeValue(forKey: capacity) ?? MLMultiArray(
            shape: [1, NSNumber(value: LogMel.channels), NSNumber(value: capacity)],
            dataType: .float32)
        defer {
            memset(mel.dataPointer, 0, mel.count * MemoryLayout<Float>.stride)
            reusableMel[capacity] = mel
        }
        let count = try transform.extract(samples, length: originalLength, into: mel)
        let length = try MLMultiArray(shape: [1], dataType: .int32)
        length[0] = NSNumber(value: count)
        let encoderInput = try MLDictionaryFeatureProvider(dictionary: ["mel": mel, "mel_length": length])
        try Task.checkCancellation()
        let encoderOutputProvider = try await encoder.compatPrediction(from: encoderInput, options: predictionOptions)
        let rawEncoderOutput = try extractFeatureValue(
            from: encoderOutputProvider, key: "encoder", errorMessage: "Invalid encoder output")
        let encoderLength = try extractFeatureValue(
            from: encoderOutputProvider, key: "encoder_length",
            errorMessage: "Invalid encoder output length")

        return (rawEncoderOutput, encoderLength[0].intValue)
    }

    /// LogMel supplies the zero tail without copying a padded audio buffer.
    nonisolated internal func frameAlignedLength(_ length: Int, allowAlignment: Bool = true) -> Int {
        let frame = ASRConstants.samplesPerEncoderFrame
        let aligned = (length + frame - 1) / frame * frame
        return allowAlignment && aligned <= ASRConstants.maxModelSamples ? aligned : length
    }
}
