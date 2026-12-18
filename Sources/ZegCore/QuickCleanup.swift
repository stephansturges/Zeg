import Foundation
import NaturalLanguage

extension DictationLanguage {
    var canUseEnglishEditor: Bool { self == .automatic || self == .english }
}

/// Decide once, on final recognition only. The English normalizer may
/// paraphrase or translate other languages. Never run it on a local edit.
enum QuickCleanup: Sendable {
    case unchanged
    case english
    case edited(String)

    private static let pause = try! NSRegularExpression(
        pattern: #"(?i)\b(?:um+|uh+m*|erm+)\b"#
    )

    static func warmUp() {
        _ = NLLanguageRecognizer.dominantLanguage(for: "This is a test of English punctuation.")
    }

    /// Keep language detection, tokenization and repairs off the UI actor.
    /// No recognizer or text is retained between utterances.
    static func prepare(_ text: String, language hint: DictationLanguage) async -> Self {
        if hint == .english { return .english }
        if hint == .automatic, text.utf8.count < 80,
           text.range(of: #"\buh+m?\b"#, options: .regularExpression) != nil,
           EnglishProse.repairingHesitations(text).isEmpty { return .english }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard var language = recognizer.dominantLanguage else { return .unchanged }
        let score = recognizer.languageHypotheses(withMaximum: 1)[language, default: 0]
        if hint == .automatic, language != .english || score < 0.60,
           englishWithoutPauses(text, recognizer: recognizer) {
            language = .english
        } else if score < (language == .english ? 0.60 : 0.80) {
            return .unchanged
        }
        guard let detected = DictationLanguage(rawValue: language.rawValue),
              hint == .automatic || hint == detected else { return .unchanged }

        let local: String
        if language == .english {
            local = text
        } else {
            // Short non-English replies without a repair need no tokenizer.
            guard !SpokenPauses.isLiteral(text) else { return .unchanged }
            local = SpokenPauses.repair(text, language: language)
            guard local != text || text.utf8.count >= 220 else { return .unchanged }
        }
        // Greek or Cyrillic in the middle of Latin prose may be a short
        // language switch that a sentence-level classifier cannot see.
        if ![.russian, .ukrainian, .bulgarian, .greek].contains(language),
           text.unicodeScalars.contains(where: {
               (0x0370...0x052F).contains($0.value) && $0.properties.isAlphabetic
           }) { return .unchanged }

        let sentences = ProseLayout.sentences(in: text, language: language)
        if sentences.count > 1 {
            for range in sentences {
                guard !Task.isCancelled else { return .unchanged }
                let sentence = text[range]
                let words = sentence.split(maxSplits: 5, whereSeparator: \.isWhitespace)
                guard words.count >= 3 else { continue }
                recognizer.reset()
                recognizer.processString(String(sentence))
                guard let other = recognizer.dominantLanguage else { continue }
                let confidence = recognizer.languageHypotheses(withMaximum: 1)[other, default: 0]
                if other != language && confidence >= 0.80 { return .unchanged }
                // A partially recognized language switch may fool the
                // sentence score. Recheck the opening phrase before passing
                // it to S1. English "um" itself can skew a short sample.
                if words.count >= 6 && confidence < 0.95 {
                    guard language == .english else { return .unchanged }
                    let opening = words.prefix(4).joined(separator: " ")
                    if pause.firstMatch(in: opening, range: NSRange(opening.startIndex..., in: opening)) != nil {
                        continue
                    }
                    recognizer.reset()
                    recognizer.processString(opening)
                    if let first = recognizer.dominantLanguage, first != .english,
                       recognizer.languageHypotheses(withMaximum: 1)[first, default: 0] >= 0.80 {
                        return .unchanged
                    }
                }
            }
        }
        if language == .english { return .english }
        guard !Task.isCancelled else { return .unchanged }
        let result = ProseLayout.paragraphs(local, language: language)
        guard result != text, CleanupPolicy().outputTextIsSafe(result, source: text) else { return .unchanged }
        return .edited(result)
    }

    // Repeated "um" can make English score as Portuguese. Retry only on
    // marked pauses. Never strip the article from "um café" to get English.
    private static func englishWithoutPauses(_ text: String, recognizer: NLLanguageRecognizer) -> Bool {
        guard text.utf8.count <= 512 else { return false }
        let range = NSRange(text.startIndex..., in: text)
        let matches = pause.matches(in: text, range: range)
        guard !matches.isEmpty else { return false }
        let literals = EnglishProse.protectedRanges(in: text)
        var marked = false
        for match in matches {
            guard let span = Range(match.range, in: text) else { return false }
            if literals.contains(where: { $0.overlaps(span) }) { continue }
            guard span.upperBound < text.endIndex, ",.?!—".contains(text[span.upperBound])
            else { return false }
            marked = true
        }
        guard marked else { return false }
        let sample = pause.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        guard sample.split(whereSeparator: { !$0.isLetter }).count >= 4 else { return false }
        recognizer.reset()
        recognizer.processString(sample)
        return recognizer.dominantLanguage == .english
            && recognizer.languageHypotheses(withMaximum: 1)[.english, default: 0] >= 0.80
    }
}

/// Remove only recognizable interruptions with words still to come.
/// In particular, "um" is a German preposition and a Portuguese article.
private enum SpokenPauses {
    private static let patterns: [NLLanguage: NSRegularExpression] = [
        .french: pattern("euh+|heu+|hum"),
        .german: pattern("äh+m*|öhm+"),
        .dutch: pattern("eh+m*|uh+m*|euh+")
    ]

    private static func pattern(_ sounds: String) -> NSRegularExpression {
        let sound = "(?i:" + sounds + ")"
        return try! NSRegularExpression(
            pattern: #"(^|[.!?] +|,? +)(\#(sound)(?:,? +\#(sound))*)(,? +)(?=[\p{L}\d])"#
        )
    }

    // Dictation about the sounds themselves, quoted examples and technical
    // text must keep their literal spelling. Contractions are ordinary prose.
    private static let literal = try! NSRegularExpression(pattern: [
        #"["“”„«»‘\x60@]|://|(?:^| )'|(?:'|’) +"#,
        #"(?i)\b(?:mots?|termes?|expressions?|lettres?|(?:le|du|un) son|nom|fichiers?|signifie|interjection|exactement|bruit de bouche|dis|dit|dire|écri\p{L}*|orthographe|garde|supprime|remplace|hésitation)\b"#,
        #"(?i)\b(?:wort|wörter|laut|datei|name[n]?|buchstaben?|sag|sagen|sagt|schreib|schreibe|schreiben|zitat|füller|füllwort)\b"#,
        #"(?i)\b(?:woord|woorden|letter|naam|bestand|zeg|zegt|zeggen|schrijf|schrijven|tussenwerpsel|klank)\b"#
    ].joined(separator: "|"))

    static func isLiteral(_ text: String) -> Bool {
        TranscriptFidelity.namesAPause(text)
            || literal.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    // Only collapse narrow, repeated starts. Pairs like "nous nous" and
    // "die die" are grammatical and a repeated "non" may be emphatic.
    private static let restarts: [NLLanguage: NSRegularExpression] = [
        .french: try! NSRegularExpression(pattern: #"\b([Jj]e|du)(?:,? +(?!\p{Lu})(?i:\1))+(?= [\p{L}\d])"#),
        .german: try! NSRegularExpression(pattern: #"\b(vor)(?:,? +\1){2,}(?= [\p{L}\d])"#),
        .dutch: try! NSRegularExpression(pattern: #"\b(voor)(?:,? +\1){2,}(?= [\p{L}\d])"#)
    ]

    static func repair(_ text: String, language: NLLanguage) -> String {
        guard let restart = restarts[language] else { return text }
        let spoken = removingPauses(in: text, language: language)
        return restart.stringByReplacingMatches(in: spoken, range: NSRange(spoken.startIndex..., in: spoken),
                                                withTemplate: "$1")
    }

    private static let introduction = try! NSRegularExpression(
        pattern: #"(?i)(?:^|[.!?,] +)(?:pour|après|avant|si|quand|lorsque|falls|wenn|weil|obwohl|als|wanneer|omdat)\b[^,.!?]{0,80}$"#
    )

    private static let independentClause = try! NSRegularExpression(
        pattern: #"^(?:der|die|das|ein|eine) \p{L}+ (?:ist|sind|war|kann|hat|wird|bleibt)\b"#
    )

    private static func keepsComma(before: Substring, after: Substring) -> Bool {
        let clause = String(before.suffix(88)).lowercased()
        let next = after.prefix(48).lowercased()
        return introduction.firstMatch(in: clause, range: NSRange(clause.startIndex..., in: clause)) != nil
            || independentClause.firstMatch(in: next, range: NSRange(next.startIndex..., in: next)) != nil
            || ["alors", "bon", "oui", "non", "ensuite", "voyons", "nein", "ja", "also", "nee", "nou"]
                .contains { clause == $0 || clause.hasSuffix(" " + $0) }
            || ["mais ", "même ", "je me corrige", "petite parenthèse", "pardon", "dass ", "weil ",
                "wenn ", "aber ", "maar ", "al is ", "ik bedoel "].contains { next.hasPrefix($0) }
    }

    private static func removingPauses(in text: String, language: NLLanguage) -> String {
        guard let pattern = patterns[language],
              text.split(maxSplits: 3, whereSeparator: \.isWhitespace).count >= 4 else { return text }
        var result = ""
        var start = text.startIndex
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let span = Range(match.range, in: text),
                  let prefix = Range(match.range(at: 1), in: text),
                  let sound = Range(match.range(at: 2), in: text) else { continue }
            let lead = text[prefix]
            let initial = lead.isEmpty || lead.first.map { ".!?".contains($0) } == true
            let pause = text[sound]
            guard !pause.dropFirst().contains(where: \.isUppercase),
                  initial || pause.first?.isLowercase == true else { continue }
            // Short interjections can be deliberate. Require punctuation
            // on both sides unless this is the start of the sentence.
            if ["eh", "uh", "hum"].contains(pause.lowercased()),
               (!initial && lead.first != ",") || text[sound.upperBound] != "," { continue }
            result += text[start..<span.lowerBound]
            start = span.upperBound
            if initial {
                result += lead
                result += text[start].uppercased()
                start = text.index(after: start)
            } else {
                // Keep the comma after an introduction or before a clause.
                let keep = lead.first == "," && keepsComma(before: text[..<span.lowerBound], after: text[start...])
                result += keep ? ", " : " "
            }
        }
        guard start != text.startIndex else { return text }
        return result + text[start...]
    }
}
