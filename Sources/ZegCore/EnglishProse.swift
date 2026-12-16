import Foundation
import NaturalLanguage

/// Speech recognition itself needs no language hint. Only the optional
/// English editor and its spoken commands need a language decision.
enum TranscriptLanguage {
    private static let pause = try! NSRegularExpression(
        pattern: #"(?i)\b(?:um+|uh+m*|erm+)\b"#
    )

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
        if recognizer.dominantLanguage != .english
            || recognizer.languageHypotheses(withMaximum: 1)[.english, default: 0] < 0.60 {
            // A few instances of "um" can outweigh an entire English
            // sentence in favor of Portuguese. Retry only with evidence of
            // a spoken pause. The input itself and mixed-language check
            // below still use the original transcript.
            guard text.utf8.count <= 512 else { return false }
            let range = NSRange(text.startIndex..., in: text)
            let matches = pause.matches(in: text, range: range)
            guard !matches.isEmpty else { return false }
            let literals = EnglishProse.protectedRanges(in: text)
            var marked = false
            for match in matches {
                guard let span = Range(match.range, in: text) else { return false }
                // Disregard a literal example for language scoring. Never
                // strip an unmarked article from "um café" to get English.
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
            guard recognizer.dominantLanguage == .english,
                  recognizer.languageHypotheses(withMaximum: 1)[.english, default: 0] >= 0.80 else { return false }
        }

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
    static let meaningfulDoubles = ["had", "that", "no", "yes", "very", "really", "never"]
    private static let interruptedDouble = try! NSRegularExpression(
        pattern: #"(?i)\b(\#(meaningfulDoubles.joined(separator: "|")))(?:[ ,—]+\#(sounds))+[ ,—]+(?=\1\b)"#
    )
    private static let unfinished: Set<String> = [
        "a", "an", "the", "to", "we", "you", "he", "she", "i", "they", "it",
        "can", "could", "will", "would", "should", "must", "is", "are", "was",
        "and", "or", "but", "so", "that", "for", "of", "like",
    ]

    // Keep metalinguistic uses, abbreviations, and literal examples. S1 can
    // otherwise turn "the word um is a hesitation" into "the word is ...".
    private static let literal = try! NSRegularExpression(pattern: [
        #"\b(?:UM|UH|UHM|ERM|ER|AH)\b"#,
        #"(?i)\b(?:uh(?:[- ](?:oh|huh)|-uh)|mm-hmm|mhm)\b"#,
        // "Replace um with uh" names both words. "Replace um the
        // second word" is an ordinary pause and still gets cleaned.
        #"\b(?:change|replace|substitute) +(?:the +word +)?(\#(sounds))(?:,? +in +(?:this|the|my) +\p{L}+)? +(?:to|with|for) +(?:the +word +)?(\#(sounds))\b"#,
        #"(?:\b(?:words?|letters?|(?<!to )say|saying|said|spell|write|type|sound|remove|keep|called)\s+|["'“‘\x60])\#(sounds)\b"#,
        #"\b(?:\d+|one|two|three|four|five|six|seven|eight|nine|ten)\s+(?:ah|mm)\b"#,
    ].joined(separator: "|"))

    // Match up to the end of the verb, even when hesitation separates
    // it from the question or object. "Do, uh, you know, um, where..."
    // needs both words. "We should, uh, you know, um, send..." does not.
    private static let meaningfulKnow = try! NSRegularExpression(
        pattern: #"(?i)\b(?:(?:do|did|don['’]t|didn['’]t|if|whether|sure|assume|hope)(?:[ ,—]+\#(sounds))*[ ,—]+you +know\b|you +know(?=(?:[ ,—]+\#(sounds))*[ ,—]+(?:my|your|his|her|our|their|him|me|us|them|how|where|why|which|whether|when|who|whose|about|if)\b))"#
    )

    static func preservesPredicate(source: String, output: String) -> Bool {
        let count = meaningfulKnow.numberOfMatches(in: source, range: NSRange(source.startIndex..., in: source))
        return count == 0 || output.lowercased().ranges(of: "you know").count >= count
    }

    static func literalHesitations(in text: String) -> [String] {
        literal.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            if let from = Range(match.range(at: 1), in: text), let to = Range(match.range(at: 2), in: text) {
                return text[from].lowercased() + " " + text[to].lowercased()
            }
            return text[range].lowercased().split { !$0.isLetter }.last.map(String.init)
        }
    }

    // Removing a pause from "had, uh, had" exposes a real pair. It
    // isn't a newly generated echo. Only use this for checking additions.
    static func repetitionReference(_ text: String) -> String {
        interruptedDouble.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1 "
        )
    }

    // A hesitation named as a word, an interrupted auxiliary, or a
    // quotation can look exactly like a stumble to the generative editor.
    static func needsLiteralWording(_ text: String, repaired: String) -> Bool {
        let full = NSRange(text.startIndex..., in: text)
        if literal.firstMatch(in: text, range: full) != nil { return true }
        if interruptedDouble.firstMatch(in: text, range: full) != nil,
           repaired.range(of: #"(?i)\b(\w+),? +\1\b"#, options: .regularExpression) != nil { return true }
        return verbatim.matches(in: text, range: full).contains { match in
            guard let span = Range(match.range, in: text) else { return false }
            return text[span].range(of: #"(?i)\b(?:\#(sounds)|(\w+)\s+\1)\b"#, options: .regularExpression) != nil
        }
    }

    // Repeated starts are common even when ASR captured no audible "um".
    // Require a grammatical cue and an immediately repeated anchor.
    // Never infer missing content or collapse arbitrary repeated words.
    private static let restarts: [NSRegularExpression] = [
        #"(?i)\b(should|could|would|must|might) +have +it +\1 +(?=be\b)"#,
        #"(?i)\b(if|when|while) +(?:the|a|an) +\1 +(?=(?:I|you|we|they|he|she|it)\b)"#,
        #"(?i)\b(I|we|they|you) +(?:in|on|for) +(?:a|the) +\1 +(?=(?:don['’]t|didn['’]t|can|will|should|think|want)\b)"#,
        #"(?i)\b((?:I|you|we|they|he|she|it) +(?:would +like +to|like|think|want|need|have|can|could|would|should|will|don['’]t|didn['’]t)(?: +(?:to|be|have))?)(?:,? +\1)+ +(?=[a-z])"#,
        #"(?i)\b((?:when|while|if|because) +(?:I|you|we|they|he|she|it)|I['’]m|(?:we|you|they)['’]re)(?:,? +\1)+ +(?=[a-z])"#,
        #"(?i)\b(when|if|but|because|and|a)(?: +\1)+ +(?=[a-z])"#,
    ].map { try! NSRegularExpression(pattern: $0) }

    private static func repairingRestarts(_ source: String) -> String {
        guard !source.contains(where: { "\"“”‘".contains($0) }),
              !source.hasPrefix("'"), !source.contains(" '") else { return source }
        return restarts.reduce(source) { text, pattern in
            pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                             withTemplate: "$1 ")
        }
    }

    // The presence of an email, URL, quoted example or code span shouldn't
    // prevent us from repairing an unrelated hesitation elsewhere.
    private static let verbatim = try! NSRegularExpression(
        pattern: #"(?<!\S)\S*(?:@|://)\S+|\x60[^\x60]*(?:\x60|\z)|“[^”]*(?:”|\z)|"[^"]*(?:"|\z)|(?<!\w)['‘](?:[^'’\n]|['’](?=\w))+(?:['’](?!\w)|\z)"#
    )

    // S1 may change typographic quotes or move punctuation across them.
    // Don't let it edit the words of a quoted example in the process.
    static func preservesQuotations(source: String, output: String) -> Bool {
        guard source.contains(where: { "\"“‘'".contains($0) }) else { return true }
        func payloads(_ text: String) -> [[Substring]] {
            verbatim.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
                guard let span = Range(match.range, in: text),
                      let start = text[span].first, "\"“‘'".contains(start),
                      let end = text[span].last, "\"”’'".contains(end) else { return nil }
                return text[span].lowercased().split { !$0.isLetter && !$0.isNumber }
            }
        }
        let quoted = payloads(source)
        return quoted.isEmpty || payloads(output) == quoted
    }

    fileprivate static func protectedRanges(in text: String) -> [Range<String.Index>] {
        let full = NSRange(text.startIndex..., in: text)
        return (literal.matches(in: text, range: full) + verbatim.matches(in: text, range: full))
            .compactMap { Range($0.range, in: text) }.sorted { $0.lowerBound < $1.lowerBound }
    }

    static func repairingHesitations(_ text: String) -> String {
        let words = text.split { !$0.isLetter && !$0.isNumber && !"_’-'".contains($0) }
        var keys = words.map { $0.lowercased() }
        let protected = protectedRanges(in: text)
        if !protected.isEmpty {
            var ranges = protected[...]
            for i in words.indices {
                while let span = ranges.first, span.upperBound <= words[i].startIndex { ranges.removeFirst() }
                guard let span = ranges.first else { break }
                if words[i].endIndex > span.lowerBound {
                    // This token can't be a pause, a bridge or a repeated
                    // anchor. Keep the actual input untouched.
                    keys[i] = ""
                }
            }
        }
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

        // Mark a parenthetical before grouping pauses. Otherwise consuming
        // "um, you know" can leave a second "uh" stranded after the cursor.
        // A verb with an object ("you know how") is not a parenthetical.
        if pauseCount > 0, keys.contains("know") {
            let full = NSRange(text.startIndex..., in: text)
            let predicates = Set(meaningfulKnow.matches(in: text, range: full).compactMap {
                Range($0.range, in: text)?.upperBound
            })
            for i in keys.indices where keys[i] == "you" && connected(i - 1)
                && connected(i) && keys[i + 1] == "know" && connected(i + 1)
                && !predicates.contains(words[i + 1].endIndex) {
                let before = text[words[i - 1].endIndex..<words[i].startIndex]
                let after = text[words[i + 1].endIndex..<words[i + 2].startIndex]
                let punctuated = before.contains(",") && after.contains(",")
                let bracketed = pauses[i - 1] && pauses[i + 2]
                let afterLike = keys[i - 1] == "like" && after.contains(",")
                guard bracketed || (punctuated && pauses[i - 1])
                    || (pauses[i + 2] && (punctuated || afterLike)) else { continue }
                pauses[i] = true
                pauses[i + 1] = true
            }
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

        func pauseEnd(from start: Int) -> Int {
            var last = start
            while connected(last) {
                if pauses[last + 1] {
                    last += 1
                } else if (conjunctions.contains(keys[last + 1]) || keys[last + 1] == "like"),
                          connected(last + 1), pauses[last + 2] {
                    last += 2
                } else { break }
            }
            return last
        }

        // A recognizer can put a full stop inside "we need to, um. We
        // need to". Only cross it for a repeated, unfinished phrase.
        func restartEnd(before first: Int, after last: Int) -> Int? {
            guard connected(first - 1), last + 1 < words.count else { return nil }
            var right = last + 1
            if connected(last), keys[right] == "and", connected(right),
               keys[right + 1] == "then", connected(right + 1) {
                right += 2
            }
            let interrupted = right != last + 1 || !connected(last)
            if interrupted {
                guard unfinished.contains(keys[first - 1]),
                      right != last + 1 || text[words[last].endIndex..<words[right].startIndex] == ". "
                else { return nil }
            }
            let minimum = interrupted || !unfinished.contains(keys[first - 1]) ? 2 : 1
            for count in stride(from: min(5, first, keys.count - right), through: minimum, by: -1) {
                let left = first - count
                // In "that, um, that we should", a new subject signals
                // a restart. In "that, um, that is right", the second
                // "that" is itself the subject.
                if count == 1, keys[left] == "that", connected(right),
                   !["i", "we", "you", "he", "she", "it", "they", "there", "the", "an", "a"].contains(keys[right + 1]) {
                    continue
                }
                guard !keys[left..<first].contains(""),
                      keys[left..<first].elementsEqual(keys[right..<(right + count)]),
                      (left..<(first - 1)).allSatisfy(connected),
                      (right..<(right + count - 1)).allSatisfy(connected) else { continue }
                // "I asked who he was, um, and then he was gone" contains
                // two complete clauses, even though their edges match.
                if interrupted, !["the", "a", "an", "to"].contains(keys[first - 1]) {
                    guard !connected(left - 1), ["would", "could", "should"].contains(keys[first - 1])
                    else { continue }
                }
                return right + count - 1
            }
            return nil
        }

        // A repeated inflected verb before a particle is usually a stumble.
        // Require an explicit subject, so that a noun doing double duty in
        // "one of these lights lights up" keeps both of its occurrences.
        var lexicalTagger: NLTagger?
        func stutteredVerb(at i: Int) -> Bool {
            guard i >= 2, connected(i - 2), connected(i), !keys[i].isEmpty,
                  text[words[i - 1].endIndex..<words[i].startIndex].allSatisfy({ $0 == " " }),
                  words[i] == words[i - 1], words[i].first?.isLowercase == true else { return false }
            if keys[i] == "be" { return true }
            guard keys[i].hasSuffix("s") || keys[i].hasSuffix("ed") || keys[i].hasSuffix("ing"),
                  ["up", "down", "out", "in", "on", "off", "back", "away", "over"].contains(keys[i + 1])
            else { return false }
            let subject = keys[i - 2]
            if ["he", "she", "it", "we", "you", "they"].contains(subject) { return true }
            guard !subject.hasSuffix("s"), !isPartitive(in: keys, before: i - 1) else { return false }
            if lexicalTagger == nil {
                let tagger = NLTagger(tagSchemes: [.lexicalClass])
                tagger.string = text
                tagger.setLanguage(.english, range: text.startIndex..<text.endIndex)
                lexicalTagger = tagger
            }
            return lexicalTagger?.tag(at: words[i - 2].startIndex, unit: .word, scheme: .lexicalClass).0 == .noun
        }

        var cursor = text.startIndex
        var output = ""
        var index = 0
        while index < words.count {
            if index > 0, keys[index] == keys[index - 1],
               connected(index - 1),
               ["the", "an", "i", "we", "you", "they"].contains(keys[index]) || stutteredVerb(at: index),
               words[index - 1].endIndex >= cursor {
                output += text[cursor..<words[index - 1].endIndex]
                cursor = words[index].endIndex
                index += 1
                continue
            }
            guard pauses[index] else { index += 1; continue }
            var first = index
            var last = pauseEnd(from: index)
            index = last + 1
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

            // Handle several attempts in one edit. The write cursor must
            // never move into the next pause in the middle of a restart.
            var restart = false
            while let next = restartEnd(before: first, after: last) {
                restart = true
                last = next
                guard connected(last), pauses[last + 1] else { break }
                last = pauseEnd(from: last + 1)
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
                } else if ["however", "finally", "next", "meanwhile", "separately"].contains(keys[first - 1])
                    || (keys[first - 1] == keys[last + 1] && ["no", "yes", "very", "really", "never"].contains(keys[last + 1]))
                    || (keys[last + 1] == "and" && connected(last + 1) && keys[last + 2] == "then"),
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
        // Removing pauses can expose restarts such as "if the, um, if I".
        if cursor == text.startIndex {
            output = text
        } else {
            output += text[cursor...]
            output = output.trimmingCharacters(in: .whitespaces)
        }
        return protected.isEmpty ? repairingRestarts(output) : output
    }

    // In "one of the wall switches switches on", a plural noun is
    // followed by a singular verb. An intervening modifier can look like
    // the subject on its own.
    static func isPartitive<T: StringProtocol>(in words: [T], before index: Int) -> Bool {
        words[max(0, index - 6)..<index].indices.contains { i in
            i > 0 && words[i] == "of"
                && ["one", "each", "either", "neither", "any"].contains(String(words[i - 1]))
        }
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
