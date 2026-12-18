import Foundation

enum SmartText {
    static func contains(_ words: [String], _ part: [String]) -> Bool {
        guard !part.isEmpty, part.count <= words.count else { return false }
        return (0...(words.count-part.count)).contains { words[$0..<($0+part.count)].elementsEqual(part) }
    }

    private static let digits: [String:String] = {
        let counts = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty"
        var numbers = [String:String]()
        for (i,key) in counts.split(separator: " ").enumerated() { numbers[String(key)] = String(i) }
        for (i,key) in "thirty forty fifty sixty seventy eighty ninety".split(separator: " ").enumerated() {
            numbers[String(key)] = String(30 + i * 10)
        }
        return numbers
    }()

    static func numberKey(_ word: String) -> String {
        let key = word.lowercased().replacingOccurrences(of: "’", with: "'")
        return digits[key] ?? key
    }

    static func figures(_ s: String) -> [String] {
        SmartSpeech.comparingCardinals(s).smartWords.map(numberKey).filter { Int($0) != nil }
    }

    static func unsafeMarkup(_ s: String) -> Bool {
        s.has(#"<\||\|>|</?(?:think|analysis|reasoning|task|speech|transcript|draft|editing|meaning|tone|possible_omission|sentence)>|^(?:I need to (?:edit|consider|write)|The user wants|We need to (?:edit|analy[sz]e))"#)
            || s.unicodeScalars.contains { $0.properties.generalCategory == .control && $0 != "\n" && $0 != "\t" }
    }

    struct Output: Sendable {
        let text: String
        let warning: String?
    }
}
