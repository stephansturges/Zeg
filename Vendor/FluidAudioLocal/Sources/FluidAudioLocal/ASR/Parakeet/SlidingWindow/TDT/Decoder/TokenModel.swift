// Zeg's in-memory adapter for the bundled TranscribePsy2 token graphs.
import Accelerate
@preconcurrency import CoreML
import Foundation

/// A model component has exactly one implementation at a time. Parallel
/// windows share weights. BNNS graph workspace is mutable, so only one
/// caller at a time may bind its input and output buffers.
public final class TokenModel: @unchecked Sendable {
    public enum Role: Sendable { case decoder, joint }

    let identity = UUID()
    private let lock = NSLock()
    private let url: URL
    private var graph: (any TokenGraph)?
    private var fallback: MLModel?

    public init(contentsOf url: URL, role: Role) throws {
        self.url = url
        if #available(macOS 26, *) {
            graph = try? AccelerateTokenGraph(url: url, role: role)
        }
        if graph == nil { _ = try coreML() }
    }

    public var usesAccelerate: Bool { lock.withLock { graph != nil } }

    func execute(_ buffers: [MLMultiArray], encoderFrame: UnsafeMutableRawPointer? = nil) -> Bool {
        lock.withLock {
            guard let graph else { return false }
            do {
                try graph.execute(buffers, encoderFrame: encoderFrame)
                return true
            } catch {
                // A failed prediction uses the same weights via Core ML.
                // Input and output never alias, so it is safe to retry.
                self.graph = nil
                return false
            }
        }
    }

    func coreML() throws -> MLModel {
        try lock.withLock {
            if let fallback { return fallback }
            graph = nil
            let configuration = MLModelConfiguration()
            configuration.computeUnits = .cpuOnly
            let model = try MLModel(contentsOf: url, configuration: configuration)
            fallback = model
            return model
        }
    }
}

private protocol TokenGraph {
    func execute(_ buffers: [MLMultiArray], encoderFrame: UnsafeMutableRawPointer?) throws
}

@available(macOS 26, *)
private final class AccelerateTokenGraph: TokenGraph {
    private let context: BNNSGraph.Context
    private let indices: [Int]
    private var arguments: [BNNSTensor]

    init(url: URL, role: TokenModel.Role) throws {
        // Use the normal multithreaded math kernels. Single-threaded LSTM
        // kernels can round differently from the shipped Core ML decoder.
        let context = try BNNSGraph.Context(compileFromPath: url.path)
        let order = switch role {
        case .decoder: ["targets", "target_length", "h_in", "c_in", "decoder", "h_out", "c_out"]
        case .joint: ["encoder_step", "decoder_step", "token_id", "token_prob", "duration", "scores"]
        }
        let names = context.argumentNames()
        guard names.count == order.count, Set(names) == Set(order) else { throw ASRError.invalidAudioData }
        self.context = context
        self.indices = names.map { order.firstIndex(of: $0)! }
        self.arguments = try names.map { name in
            guard let t = context.tensor(argument: name, fillKnownDynamicShapes: true),
                  name == "scores" ? t.data_type == .float16 : (t.data_type == .float || t.data_type == .int32)
            else {
                throw ASRError.processingFailed("Unsupported token graph argument")
            }
            return t
        }
    }

    func execute(_ buffers: [MLMultiArray], encoderFrame: UnsafeMutableRawPointer?) throws {
        guard buffers.count == arguments.count else { throw ASRError.invalidAudioData }
        // The input arrays and all result backings are dense. Never let a
        // borrowed pointer outlive the synchronous graph call.
        defer {
            for i in arguments.indices { arguments[i].data = nil }
            withExtendedLifetime(buffers) {}
        }
        for i in arguments.indices {
            let buffer = buffers[indices[i]]
            let expected: MLMultiArrayDataType = switch arguments[i].data_type {
            case .float16: .float16
            case .float: .float32
            default: .int32
            }
            guard buffer.count == arguments[i].count, buffer.dataType == expected else {
                throw ASRError.processingFailed("Mismatched token graph tensor")
            }
            // Joint input zero normally points into a dense encoder row.
            if indices[i] == 0, let encoderFrame {
                arguments[i].data = encoderFrame
            } else {
                arguments[i].data = buffer.dataPointer
            }
            arguments[i].data_size_in_bytes = buffer.count * (expected == .float16 ? 2 : 4)
        }
        try context.executeFunction(arguments: &arguments)
    }
}
