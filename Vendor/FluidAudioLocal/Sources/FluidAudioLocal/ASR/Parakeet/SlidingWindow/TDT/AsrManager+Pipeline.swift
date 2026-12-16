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
        globalFrameOffset: Int = 0,
        language: Language? = nil,
        emitTokensAfterGlobalFrame: Int? = nil,
        initialTimeIndexOverride: Int? = nil
    ) async throws -> (hypothesis: TdtHypothesis, encoderSequenceLength: Int) {

        guard let encoder = asrModels?.encoder else { throw ASRError.notInitialized }
        guard AudioActivity.hasDynamics(samples) else {
            return (TdtHypothesis(decState: decoderState), ASRConstants.calculateEncoderFrames(from: originalLength))
        }
        let transform = try melBank ?? LogMel()
        melBank = transform

        // Lease a dense feature buffer until the asynchronous prediction returns.
        // Another call entering this actor must never mutate an in-flight input.
        // The encoder expects a dense 1,501-wide row. Tile alignment inserts
        // padding after every row, scrambling all but the first mel band.
        let mel = try reusableMel ?? MLMultiArray(
            shape: [1, NSNumber(value: LogMel.channels), NSNumber(value: LogMel.capacity)],
            dataType: .float32)
        reusableMel = nil
        defer {
            memset(mel.dataPointer, 0, mel.count * MemoryLayout<Float>.stride)
            reusableMel = mel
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

        let encoderSequenceLength = encoderLength[0].intValue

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

    /// LogMel supplies the zero tail without copying a padded audio buffer.
    nonisolated internal func frameAlignedLength(_ length: Int, allowAlignment: Bool = true) -> Int {
        let frame = ASRConstants.samplesPerEncoderFrame
        let aligned = (length + frame - 1) / frame * frame
        return allowAlignment && aligned <= ASRConstants.maxModelSamples ? aligned : length
    }
}
