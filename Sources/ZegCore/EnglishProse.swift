import Foundation
import NaturalLanguage

/// Speech recognition itself needs no language hint. Only the optional
/// English editor and its spoken commands need a language decision.
enum TranscriptLanguage {
    static func warmUp() {
        _ = NLLanguageRecognizer.dominantLanguage(for: "This is a test of English punctuation.")
    }

    /// Runs off the UI actor on final text. Do not retain the recognizer
    /// or its input across utterances.
    static func allowsEnglishCleanup(_ text: String) async -> Bool {
        // A chain of hesitations has too little language evidence. Keep
        // single words like Portuguese "um" and spoken abbreviations safe.
        if text.utf8.count < 80, text.range(of: #"\buh+m?\b"#, options: .regularExpression) != nil,
           EnglishProse.repairingHesitations(text).isEmpty { return true }
        // The two non-Latin alphabets supported by the larger model can
        // appear in the middle of otherwise fluent English.
        if text.unicodeScalars.contains(where: {
            (0x0370...0x052F).contains($0.value) && $0.properties.isAlphabetic
        }) { return false }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard recognizer.dominantLanguage == .english,
              recognizer.languageHypotheses(withMaximum: 1)[.english, default: 0] >= 0.60
        else { return false }

        // A long English passage can drown out a second language in the
        // overall score. Leave mixed dictations intact, including commands.
        let sentences = EnglishProse.sentences(in: text)
        guard sentences.count > 1 else { return true }
        for range in sentences {
            guard !Task.isCancelled else { return false }
            let sentence = text[range]
            guard sentence.split(maxSplits: 2, whereSeparator: \.isWhitespace).count >= 3 else { continue }
            recognizer.reset()
            recognizer.processString(String(sentence))
            if let language = recognizer.dominantLanguage, language != .english,
               recognizer.languageHypotheses(withMaximum: 1)[language, default: 0] >= 0.80 {
                return false
            }
        }
        return true
    }
}

/// Runs on the cleanup queue, only for ordinary English prose. Work on
/// ranges in the original text so untouched punctuation and spacing survive.
enum EnglishProse {
    // The controller only enables cleanup for English. Do not treat "mm",
    // "mhm", "right", "okay" or "like" as disposable words.
    private static let sounds = #"(?:um+|uh+m*|erm*|[ae]hm+|[ae]h+|hm+|m{3,})"#
    private static let hesitation = try! NSRegularExpression(pattern: #"^\#(sounds)$"#)
    private static let reactions: Set<String> = ["ah", "eh", "hm", "hmm", "mmm"]
    private static let conjunctions: Set<String> = ["and", "or"]
    private static let unfinished: Set<String> = [
        "a", "an", "the", "to", "we", "you", "he", "she", "i", "they", "it",
        "can", "could", "will", "would", "should", "must", "is", "are", "was",
        "and", "or", "but", "so", "that", "for", "of", "like",
    ]

    // Keep metalinguistic uses, abbreviations, and literal examples. S1 can
    // otherwise turn "the word um is a hesitation" into "the word is ...".
    private static let literal = try! NSRegularExpression(
        pattern: #"\b(?:UM|UH|UHM|ERM|ER|AH)\b|(?i)\b(?:uh(?:[- ](?:oh|huh)|-uh)|mm-hmm|mhm)\b|(?:\b(?:words?|letters?|(?<!to )say|saying|said|spell|write|type|sound|remove|keep|called)\s+|["'“‘`])\#(sounds)\b|\b(?:\d+|one|two|three|four|five|six|seven|eight|nine|ten)\s+(?:ah|mm)\b"#
    )

    // A phrase like "I think you know my preferences" needs its verb.
    private static let meaningfulKnow = try! NSRegularExpression(
        pattern: #"(?i)\byou know (?:my|your|his|her|our|their|him|me|us|them|how|where|why|which|whether|when|who|whose|about|if)\b"#
    )

    static func preservesPredicate(source: String, output: String) -> Bool {
        output.localizedCaseInsensitiveContains("you know")
            || meaningfulKnow.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)) == nil
    }

    static func literalHesitations(in text: String) -> [String] {
        literal.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            return text[range].lowercased().split { !$0.isLetter }.last.map(String.init)
        }
    }

    // Repeated starts are common even when ASR captured no audible "um".
    // Require a grammatical cue, a repeated anchor and ordinary spaces.
    // Never infer missing content or collapse arbitrary repeated words.
    private static let restarts: [NSRegularExpression] = [
        #"(?i)\b(should|could|would|must|might) +have +it +\1 +(?=be\b)"#,
        #"(?i)\b(if|when|while) +(?:the|a|an) +\1 +(?=(?:I|you|we|they|he|she|it)\b)"#,
        #"(?i)\b(I|we|they|you) +(?:in|on|for) +(?:a|the) +\1 +(?=(?:don['’]t|didn['’]t|can|will|should|think|want)\b)"#,
        #"(?i)\b((?:I|you|we|they|he|she|it) +(?:like|think|want|need|have|can|could|would|should|will|don['’]t|didn['’]t)(?: +(?:to|be|have))?) +\1 +(?=[a-z])"#,
        #"(?i)\b(when|if|but|because|and|a) +\1 +(?=[a-z])"#,
    ].map { try! NSRegularExpression(pattern: $0) }

    private static func repairingRestarts(_ source: String) -> String {
        guard !source.contains(where: { "\"“”‘".contains($0) }),
              !source.hasPrefix("'"), !source.contains(" '") else { return source }
        return restarts.reduce(source) { text, pattern in
            pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                             withTemplate: "$1 ")
        }
    }

    static func repairingHesitations(_ source: String) -> String {
        guard !source.contains("`"), !source.contains("://"), !source.contains("@"),
              literalHesitations(in: source).isEmpty else { return source }
        let text = repairingRestarts(source)
        let words = text.split { !$0.isLetter && !$0.isNumber && !"_’-'".contains($0) }
        let keys = words.map { $0.lowercased() }
        var pauses = keys.map { hesitation.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }
        let pauseCount = pauses.count(where: { $0 })
        if pauseCount == 1, let index = pauses.firstIndex(of: true), reactions.contains(keys[index]),
           words.count == 1 || text[words[index].endIndex...].hasPrefix("!") {
            return text
        }
        // ASR sometimes puts sentence boundaries inside a continuous stall.
        // Leave isolated conjunctions, quoted keys and identifiers alone.
        if pauseCount >= 2,
           keys.indices.allSatisfy({ pauses[$0] || conjunctions.contains(keys[$0]) || keys[$0] == "like" }),
           text.allSatisfy({ $0.isLetter || $0.isWhitespace || ".,!?—".contains($0) }) {
            return ""
        }

        func connected(_ left: Int) -> Bool {
            guard left >= 0, left + 1 < words.count else { return false }
            let gap = text[words[left].endIndex..<words[left + 1].startIndex]
            return gap.allSatisfy { $0 == " " || $0 == "," || $0 == "—" }
        }

        // A stalled "and" can be transcribed as "an" or "and a".
        // Treat the article as abandoned only when the speaker resumes with
        // a new subject and verb, or a plural count. Keep "an hour", "an
        // eight minute call" and "a five-star hotel" intact.
        for article in keys.indices where keys[article] == "a" || keys[article] == "an" {
            guard connected(article - 1),
                  pauses[article - 1] || (keys[article - 1] == "and" && connected(article - 2) && pauses[article - 2])
            else { continue }
            var next = article + 1
            while next < keys.count, next - article <= 8, connected(next - 1),
                  pauses[next] || (conjunctions.contains(keys[next]) && connected(next) && pauses[next + 1]) {
                next += 1
            }
            guard connected(next - 1), connected(next) else { continue }
            let subject = ["i", "we", "you", "he", "she", "they", "it"].contains(keys[next])
            let verb = ["am", "is", "are", "was", "were", "have", "has", "will", "can", "would"].contains(keys[next + 1])
            let count = (Int(keys[next]) ?? 0) > 1
                || ["two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"].contains(keys[next])
            let plural = keys[next + 1].hasSuffix("s") || ["people", "children", "men", "women"].contains(keys[next + 1])
            pauses[article] = (subject && verb) || (count && plural)
        }

        var cursor = text.startIndex
        var output = ""
        var index = 0
        while index < words.count {
            if index > 0, keys[index] == keys[index - 1],
               ["the", "an", "i", "we", "you", "they"].contains(keys[index]), connected(index - 1),
               words[index - 1].endIndex >= cursor {
                output += text[cursor..<words[index - 1].endIndex]
                cursor = words[index].endIndex
                index += 1
                continue
            }
            guard pauses[index] else { index += 1; continue }
            var first = index
            var last = index
            // Consume a bridge only if there's another hesitation after it.
            while connected(last) {
                if pauses[last + 1] {
                    last += 1
                } else if (conjunctions.contains(keys[last + 1]) || keys[last + 1] == "like"),
                          connected(last + 1), pauses[last + 2] {
                    last += 2
                } else { break }
            }
            index = last + 1
            // Only take a parenthetical "you know" as part of a marked
            // hesitation. Leave ordinary predicates and questions to S1.
            if connected(last), connected(last + 1), connected(last + 2),
               keys[last + 1] == "you", keys[last + 2] == "know",
               text[words[last].endIndex..<words[last + 1].startIndex].contains(","),
               text[words[last + 2].endIndex..<words[last + 3].startIndex].contains(",") {
                last += 2
            }
            if first >= 3, keys[first - 3] == "like", keys[first - 2] == "you", keys[first - 1] == "know",
               (first - 3..<first).allSatisfy(connected),
               text[words[first - 1].endIndex..<words[first].startIndex].contains(",") {
                first -= 2
            }
            var droppedLike = false
            // Both recognizers sometimes hear a stalled "uh" as an article.
            // Only abandon it when the copula and the restarted noun phrase
            // are both present. Keep "like" for a possible comparison unless
            // the speaker is introducing a topic.
            let article = connected(first - 1) && keys[first - 1] == "and" ? first - 2 : first - 1
            if last > first, article >= 2, connected(last),
               ["the", "this", "that", "these", "those", "my", "our", "your", "his", "her", "their"].contains(keys[last + 1]),
               words[article] == "a" || words[article] == "an",
               keys[article - 1] == "like", ["is", "was", "are", "were"].contains(keys[article - 2]),
               ((article - 2)..<first).allSatisfy(connected) {
                let topics = ["thing", "issue", "question", "problem", "point", "idea", "about"]
                droppedLike = article >= 3 && topics.contains(keys[article - 3]) && connected(article - 3)
                first = droppedLike ? article - 1 : article
            } else if last > first, connected(first - 1), keys[first - 1] == "like",
               (!connected(first - 2) || ["so", "and", "but", "should", "can", "could", "is"].contains(keys[first - 2])
                || text[words[first - 2].endIndex..<words[first - 1].startIndex].contains(",")),
               !(connected(last) && keys[last + 1] == "to") {
                first -= 1
                droppedLike = true
            }

            // Collapse a false start such as "we need to, um, we need to".
            // Avoid guessing at emphasis, negation, or a repeated content word.
            let maximum = min(5, first, words.count - last - 1)
            var restart = false
            for count in stride(from: maximum, through: 1, by: -1) {
                let left = first - count
                guard count > 1 || unfinished.contains(keys[left]),
                      keys[left..<first].elementsEqual(keys[(last + 1)...(last + count)]),
                      (left..<(last + count)).allSatisfy(connected) else { continue }
                last += count
                restart = true
                break
            }

            let joinsLeft = connected(first - 1)
            let joinsRight = connected(last)
            let start = joinsLeft ? words[first - 1].endIndex : words[first].startIndex
            var end = joinsRight ? words[last + 1].startIndex : words[last].endIndex
            guard start >= cursor,
                  start == text.startIndex || joinsLeft || text[text.index(before: start)].isWhitespace,
                  end == text.endIndex || joinsRight || ".!?,".contains(text[end]) else { continue }
            output += text[cursor..<start]
            if joinsLeft && joinsRight {
                // In "tea, um, and uh, coffee" one conjunction still does work.
                let expectsObject = first >= 2 && ["i", "we", "they", "you"].contains(keys[first - 2])
                    && ["need", "want", "have"].contains(keys[first - 1])
                let pairedVerbs = keys[first - 1] == "like"
                    && ["dislike", "love", "hate", "respect", "admire"].contains(keys[last + 1])
                if ["hey", "hi", "hello"].contains(keys[first - 1]), keys[last + 1] == "i" {
                    output += ","
                } else if ["however", "finally", "next", "meanwhile", "separately"].contains(keys[first - 1]),
                   text[start..<words[first].startIndex].contains(",") {
                    output += ","
                } else if !restart, !droppedLike, !expectsObject, pairedVerbs || !unfinished.contains(keys[first - 1]),
                   !conjunctions.contains(keys[last + 1]),
                   let bridge = keys[first...last].first(where: conjunctions.contains) {
                    output += " " + bridge
                }
                output += " "
            } else if !joinsLeft {
                if !joinsRight {
                    while end < text.endIndex, ".!?, ".contains(text[end]) { end = text.index(after: end) }
                }
                if end < text.endIndex, text[end].isLowercase {
                    output += text[end].uppercased()
                    end = text.index(after: end)
                }
            }
            cursor = end
            index = last + 1
        }
        guard cursor != text.startIndex else { return text }
        output += text[cursor...]
        return output.trimmingCharacters(in: .whitespaces)
    }

    static func sentences(in text: String) -> [Range<String.Index>] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.setLanguage(.english)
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
    static func paragraphs(_ text: String) -> String {
        guard text.utf8.count >= 220, !text.contains(where: \.isNewline), !text.contains("`") else { return text }
        let sentences = sentences(in: text)
        if sentences.count == 1 { return splitSpokenTopics(text) }
        guard sentences.count >= 3 else { return text }
        let transitions = ["next,", "next ", "finally,", "finally ", "meanwhile,", "separately,",
                           "another thing", "the other thing", "on the other hand", "as for ", "moving on",
                           "in terms of ", "one more thing", "on a separate note"]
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
