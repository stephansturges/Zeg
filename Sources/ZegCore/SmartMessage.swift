import Foundation

/// The only instruction for the adapted editor. Model format is fixed when the
/// weights are opened. No transcript, language, tone or task selects a prompt.
public struct SmartMessage: Sendable {
    public static let instruction = "Edit the dictation in its original language. Return only the finished message. Remove hesitations and repetitions. Apply corrections and explicit deletions. Keep names, numbers, uncertainty, conditions and quotes. Use parentheses for asides and one line per list item."

    public enum Format: String, Sendable, CaseIterable {
        case chatML, gemma3, gemma4

        public var prefix: String {
            switch self {
            case .chatML:
                return "<|im_start|>system\n" + SmartMessage.instruction + "<|im_end|>\n<|im_start|>user\n"
            case .gemma3:
                return "<bos><start_of_turn>user\n" + SmartMessage.instruction + "\n\n"
            case .gemma4:
                return "<bos><|turn>system\n" + SmartMessage.instruction + "<turn|>\n<|turn>user\n"
            }
        }
        public var suffix: String {
            switch self {
            case .chatML: return "<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n"
            case .gemma3: return "<end_of_turn>\n<start_of_turn>model\n"
            case .gemma4: return "<turn|>\n<|turn>model\n"
            }
        }
        public var end: String {
            switch self {
            case .chatML: return "<|im_end|>"
            case .gemma3: return "<end_of_turn>"
            case .gemma4: return "<turn|>"
            }
        }
    }

    public let format: Format
    public let text: String
    public init(format: Format, transcript: String) {
        self.format = format
        self.text = transcript
    }

    public var limit: Int {
        min(672, max(112, 48 + Int((0.58 * Double(text.utf8.count)).rounded(.toNearestOrEven))))
    }
}
