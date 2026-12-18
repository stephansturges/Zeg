import Foundation
import NaturalLanguage

enum ProseLayout {
    static func sentences(in text: String, language: NLLanguage = .english) -> [Range<String.Index>] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.setLanguage(language)
        tokenizer.string = text
        return tokenizer.tokens(for: text.startIndex..<text.endIndex).compactMap { range in
            var end = range.upperBound
            while end > range.lowerBound, text[text.index(before: end)].isWhitespace {
                end = text.index(before: end)
            }
            return end == range.lowerBound ? nil : range.lowerBound..<end
        }
    }

    /// Keep hand-formatted text and short replies as-is. Prefer a change of
    /// topic, otherwise split a sustained run at a complete sentence.
    static func paragraphs(_ text: String, language: NLLanguage = .english) -> String {
        guard text.utf8.count >= 220, !text.contains(where: \.isNewline), !text.contains("`") else { return text }
        let sentences = sentences(in: text, language: language)
        if sentences.count == 1 { return language == .english ? splitSpokenTopics(text) : text }
        guard sentences.count >= 3 else { return text }
        let transitions: [String] = switch language {
        case .english:
            ["next,", "next ", "finally,", "finally ", "meanwhile,", "separately,",
             "another thing", "the other thing", "on the other hand", "as for ", "moving on",
             "in terms of ", "one more thing", "on a separate note"]
        case .french: ["ensuite,", "enfin,", "par ailleurs,", "autre chose", "en ce qui concerne "]
        case .german: ["als nächstes ", "außerdem ", "zum schluss ", "ein weiterer punkt "]
        case .dutch: ["vervolgens ", "daarnaast ", "tot slot ", "ten slotte ", "wat betreft "]
        default: []
        }
        var start = 0
        var result = ""
        for index in 2..<sentences.count where index - start >= 2 {
            let previous = sentences[index - 1].upperBound
            let current = sentences[index].lowerBound
            guard ".!?".contains(text[text.index(before: previous)]),
                  text[previous..<current].allSatisfy(\.isWhitespace) else { continue }
            let run = text[sentences[start].lowerBound..<previous]
            let lead = text[sentences[index]].prefix(24).lowercased()
            let changesTopic = transitions.contains { lead.hasPrefix($0) }
            let lastSentence = index == sentences.count - 1
            if (changesTopic && run.utf8.count >= 90 && (!lastSentence || text[current...].utf8.count >= 70))
                || (!lastSentence && index - start >= 3 && run.utf8.count >= 200) {
                result += run + "\n\n"
                start = index
            }
        }
        guard start != 0 else { return text }
        return result + text[sentences[start].lowerBound...]
    }

    // A long unpunctuated run has no sentence boundaries to work with.
    // Split only at an explicit spoken transition with prose on both sides.
    private static let topic = try! NSRegularExpression(
        pattern: #"(?i)[, ]+(?=(?:and (?:the (?:other|next|second|final|last)|one more) thing (?:is|I (?:want|wanted) to)|on a separate note)\b)"#
    )

    private static func splitSpokenTopics(_ text: String) -> String {
        guard text.utf8.count >= 350, !text.contains("://"), !text.contains("@"),
              !text.contains(where: { "\"“”".contains($0) }) else { return text }
        var result = ""
        var start = text.startIndex
        for match in topic.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let gap = Range(match.range, in: text),
                  text[start..<gap.lowerBound].utf8.count >= 150,
                  text[gap.upperBound...].utf8.count >= 65 else { continue }
            result += text[start..<gap.lowerBound] + ".\n\n" + text[gap.upperBound].uppercased()
            start = text.index(after: gap.upperBound)
        }
        return result + text[start...]
    }
}
