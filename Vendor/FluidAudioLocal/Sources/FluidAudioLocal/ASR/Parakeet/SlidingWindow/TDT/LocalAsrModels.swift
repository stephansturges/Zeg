// Derived from FluidAudio 0.15.5 at revision
// 19600a485baa4998812e4654b70d2bab8f2c9949, licensed under Apache-2.0.
// Modified for Zeg: 2026-08-10. Removed every download, cache, model-hub,
// and automatic-recovery API; retained only local Core ML model value types.

// Modified for Zeg on 2026-12-16 to accept shared token graphs.
@preconcurrency import CoreML
import Foundation

public enum AsrModelVersion: Equatable, Sendable {
    case multilingual
    case compact

    public var encoderHiddenSize: Int { self == .compact ? 640 : 1024 }
    public var decoderLayers: Int { self == .compact ? 1 : 2 }
    public static let blankId = 8202
}

public struct AsrModels: Sendable {
    public let encoder: MLModel
    public let decoder: TokenModel
    public let joint: TokenModel
    public let vocabulary: [Int: String]
    public let version: AsrModelVersion

    public init(
        encoder: MLModel,
        decoder: TokenModel,
        joint: TokenModel,
        vocabulary: [Int: String],
        version: AsrModelVersion
    ) {
        self.encoder = encoder
        self.decoder = decoder
        self.joint = joint
        self.vocabulary = vocabulary
        self.version = version
    }

    public static func optimizedPredictionOptions() -> MLPredictionOptions {
        let options = MLPredictionOptions()
        options.outputBackings = [:]
        return options
    }
}
