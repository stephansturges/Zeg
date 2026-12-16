// Derived from FluidAudio 0.15.5 at revision
// 19600a485baa4998812e4654b70d2bab8f2c9949, licensed under Apache-2.0.
// Modified for Zeg on 2026-12-16 to use shared token graphs and dense reusable outputs.
@preconcurrency import CoreML
import Foundation

/// Immutable LSTM outputs for one recording. The predictor only consumes
/// token IDs. The acoustic encoder and joint classifier still evaluate the
/// current audio and select every token, even on a full prefix match.
public struct TdtPredictorPrefix: Sendable {
    struct Step: Sendable {
        let token: Int
        let hidden: MLMultiArray
        let cell: MLMultiArray
        let projection: MLMultiArray
    }

    static let limit = 80
    var decoder: UUID?
    var steps: [Step] = []
    public init() {}
}

/// Manages LSTM hidden and cell states for the TranscribePsy2 decoder.
public struct TdtDecoderState: Sendable {
    public internal(set) var prefix: TdtPredictorPrefix?
    var hiddenState: MLMultiArray
    var cellState: MLMultiArray
    // Each prediction reads one pair and writes the other, never in place.
    var spareHidden: MLMultiArray?
    var spareCell: MLMultiArray?
    /// Stores the last decoded token from the previous audio chunk.
    /// Used for maintaining linguistic context across chunk boundaries in streaming ASR.
    /// When processing a new chunk, the decoder starts with this token instead of SOS,
    /// ensuring proper context continuity for real-time transcription.
    var lastToken: Int?

    // Cached CoreML "decoder" output used for the very first Joint at utterance/chunk start.
    // This mirrors NeMo's behavior where SOS == blankId is used only to prime the predictor.
    var predictorOutput: MLMultiArray?

    /// Time jump tracking for streaming TDT decoding.
    /// Represents how far ahead the decoder has progressed relative to encoder frames.
    /// Formula: timeJump = timeIndices - encoderSequenceLength
    /// - nil: First chunk or no streaming context
    /// - negative: Decoder hasn't processed all encoder frames yet
    /// - positive: Decoder has advanced beyond current encoder frames
    /// - zero: Decoder exactly at the end of encoder frames
    var timeJump: Int?

    /// Initialize decoder state with specified number of LSTM layers.
    /// - Parameter decoderLayers: Number of decoder LSTM layers (default: 2)
    ///   Compact has one layer and Multilingual has two. Both arrays are zeroed on allocation.
    public init(decoderLayers: Int = 2, prefix: TdtPredictorPrefix? = nil) throws {
        self.prefix = prefix
        // Both token paths take dense state. Start every utterance at zero.
        let shape: [NSNumber] = [NSNumber(value: decoderLayers), 1, NSNumber(value: ASRConstants.decoderHiddenSize)]
        hiddenState = try MLMultiArray(shape: shape, dataType: .float32)
        cellState = try MLMultiArray(shape: shape, dataType: .float32)
        memset(hiddenState.dataPointer, 0, hiddenState.count * MemoryLayout<Float>.stride)
        memset(cellState.dataPointer, 0, cellState.count * MemoryLayout<Float>.stride)
    }

    mutating func update(from decoderOutput: MLFeatureProvider) {
        hiddenState = decoderOutput.featureValue(for: "h_out")?.multiArrayValue ?? hiddenState
        cellState = decoderOutput.featureValue(for: "c_out")?.multiArrayValue ?? cellState
    }

    /// Finalize the decoder state for the last chunk
    /// Clears cached outputs and streaming-specific state while preserving linguistic context
    mutating func finalizeLastChunk() {
        // Clear predictor output cache to ensure clean state
        predictorOutput = nil

        // Clear time jump since there are no more chunks
        timeJump = nil

        // Keep lastToken for linguistic context - this may be useful for final post-processing
        // Keep LSTM states as they represent the final linguistic context
    }
}
