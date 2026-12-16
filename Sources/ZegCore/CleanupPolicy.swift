import Foundation

public protocol CleanupTokenCounting: Sendable {
    func tokenCount(for text: String) throws -> Int
}

public struct CleanupPolicy: Sendable {
    public struct Limits: Equatable, Sendable {
        public let contextTokens: Int
        public let safeSinglePassInputTokens: Int
        fileprivate static let proseSentenceCap = 80
        fileprivate static let proseRequestCap = 100
        fileprivate let maximumProseSentenceTokens: Int

        // Normal chunks and structured commands stay small. A single longer
        // sentence can still fit comfortably in a two-second prose request.
        public init(contextTokens: Int = 512, safeSinglePassInputTokens: Int? = nil) {
            self.contextTokens = contextTokens
            self.safeSinglePassInputTokens = safeSinglePassInputTokens ?? 42
            self.maximumProseSentenceTokens = safeSinglePassInputTokens ?? Self.proseSentenceCap
            precondition(contextTokens > 0 && self.safeSinglePassInputTokens > 0)
        }
    }

    public let limits: Limits

    public init(limits: Limits = Limits()) {
        self.limits = limits
    }

    func passthrough(_ transcript: FinalTranscript) -> InsertableTranscript {
        InsertableTranscript(
            sessionID: transcript.sessionID,
            text: transcript.text,
            origin: .original
        )
    }

    public func fallback(
        for input: NormalizationInput,
        reason: CleanupFallbackReason
    ) -> InsertableTranscript {
        let origin: InsertableTranscript.Origin = input.parse.directive == nil
            ? .original
            : .directiveStrippedFallback(reason)
        return InsertableTranscript(
            sessionID: input.sessionID,
            text: String(input.text),
            origin: origin,
            format: input.format
        )
    }

    public func cleaned(
        for input: NormalizationInput,
        text: String
    ) -> InsertableTranscript {
        InsertableTranscript(sessionID: input.sessionID, text: text, origin: .cleaned, format: input.format)
    }

    public func plan(
        input: NormalizationInput,
        promptTokenCount: Int,
        tokenCounter: any CleanupTokenCounting
    ) throws -> CleanupExecutionPlan {
        let text = String(input.text)
        let inputTokens = try tokenCounter.tokenCount(for: text)
        guard inputTokens > 0 else { return .fallback(.inputTooLong) }

        if inputTokens <= limits.safeSinglePassInputTokens {
            guard let budget = budget(
                inputTokens: inputTokens,
                promptTokenCount: promptTokenCount,
                format: input.format
            ) else {
                return .fallback(.inputTooLong)
            }
            return .singlePass(NormalizationChunk(text: text, budget: budget))
        }

        guard input.format == .proseGeneral else {
            return .fallback(.inputTooLong)
        }
        // A wall of text cannot finish autoregressive decoding in the
        // interactive budget. Plan local edits up front, never splice a
        // partially generated response into the original.
        guard inputTokens <= Limits.proseRequestCap else { return .localProse }
        let sentences = EnglishProse.sentences(in: text)
        guard !sentences.isEmpty else { return .fallback(.inputTooLong) }

        var chunks: [NormalizationChunk] = []
        var index = 0
        while index < sentences.count {
            let start = index == 0 ? text.startIndex : sentences[index].lowerBound
            let separator = index == 0 ? "" : String(text[sentences[index - 1].upperBound..<start])
            var end = sentences[index].upperBound
            var count = try tokenCounter.tokenCount(for: String(text[start..<end]))
            guard count <= limits.maximumProseSentenceTokens else {
                return count > Limits.proseSentenceCap ? .localProse : .fallback(.inputTooLong)
            }
            index += 1
            while index < sentences.count {
                let next = sentences[index].upperBound
                let combined = try tokenCounter.tokenCount(for: String(text[start..<next]))
                guard combined <= limits.safeSinglePassInputTokens else { break }
                count = combined
                end = next
                index += 1
            }
            guard let budget = budget(
                inputTokens: count,
                promptTokenCount: promptTokenCount,
                format: .proseGeneral
            ) else { return .fallback(.inputTooLong) }
            chunks.append(NormalizationChunk(
                text: String(text[start..<end]),
                budget: budget,
                separatorBefore: separator
            ))
        }
        return chunks.count == 1 ? .singlePass(chunks[0]) : .chunks(chunks)
    }

    public func validate(
        _ generation: CleanupGenerationResult,
        for input: NormalizationInput,
        budget: CleanupTokenBudget
    ) -> CleanupValidationResult {
        guard generation.reachedEndOfGeneration else { return .fallback(.truncated) }
        guard generation.outputTokens <= budget.maximumNewTokens else { return .fallback(.truncated) }

        let output = generation.text
        let source = String(input.text)
        if output.isEmpty {
            return isFillerOnly(source) ? .accepted("") : .fallback(.invalidOutput)
        }
        guard !output.allSatisfy(\.isWhitespace), outputTextIsSafe(output, source: source) else {
            return .fallback(.invalidOutput)
        }
        return .accepted(output)
    }

    func outputTextIsSafe(_ output: String, source: String) -> Bool {
        guard output.unicodeScalars.allSatisfy(isAllowedOutputScalar) else { return false }
        guard !containsContractLeak(output) else { return false }
        guard output.utf8.count <= max(source.utf8.count * 4, source.utf8.count + 256) else {
            return false
        }
        guard !hasUngroundedRepetition(output, source: source) else { return false }
        return protectedContentIsGrounded(source: source, output: output)
    }

    private func budget(
        inputTokens: Int,
        promptTokenCount: Int,
        format: CleanupFormat
    ) -> CleanupTokenBudget? {
        let remaining = limits.contextTokens - promptTokenCount - inputTokens
        guard remaining >= format.minimumOutputTokens else { return nil }
        let documentedCeiling = (13 * inputTokens + 9) / 10 + 32
        let maximum = min(
            remaining,
            max(documentedCeiling, format.minimumOutputTokens)
        )
        guard maximum >= format.minimumOutputTokens else { return nil }
        return CleanupTokenBudget(inputTokens: inputTokens, maximumNewTokens: maximum)
    }

    private func isAllowedOutputScalar(_ scalar: Unicode.Scalar) -> Bool {
        if scalar == "\t" || scalar == "\n" { return true }
        if scalar.value < 0x20 { return false }
        if scalar.value == 0x7F
            || scalar.value == 0x85
            || scalar.value == 0x2028
            || scalar.value == 0x2029
            || scalar.value == 0xFFFD {
            return false
        }
        return true
    }

    private func containsContractLeak(_ output: String) -> Bool {
        let lowered = output.lowercased()
        return lowered.contains("<|im_start|>")
            || lowered.contains("<|im_end|>")
            || lowered.contains("<think>")
            || lowered.contains("</think>")
            || lowered.contains("[styling:")
            || lowered.contains("[structure:")
            || lowered.contains("[context:")
            || lowered.contains("you are a text normalizer for speech-to-text transcripts")
    }

    private func isFillerOnly(_ input: String) -> Bool {
        !input.isEmpty && EnglishProse.repairingHesitations(input).isEmpty
    }

    private func hasUngroundedRepetition(_ output: String, source: String) -> Bool {
        func words(_ text: String) -> [Substring] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }
        }
        func doubles(in words: [Substring]) -> [Substring: Int] {
            var result: [Substring: Int] = [:]
            for i in words.indices.dropFirst() where words[i] == words[i - 1] {
                result[words[i], default: 0] += 1
            }
            return result
        }
        func counts(in words: [Substring]) -> [String: Int] {
            guard words.count >= 12 else { return [:] }
            var result: [String: Int] = [:]
            for index in 0...(words.count - 3) {
                result[words[index...index + 2].joined(separator: " "), default: 0] += 1
            }
            return result
        }
        // Check both directions. The editor sometimes deletes auxiliary
        // verbs and emphatic replies as if they were false starts.
        guard output != source else { return false }
        let tokens = words(output)
        let originalWords = words(source)
        let pairs = doubles(in: tokens)
        let originalPairs = doubles(in: originalWords)
        if pairs.contains(where: { $0.value > originalPairs[$0.key, default: 0] }) {
            let grounded = doubles(in: words(EnglishProse.repetitionReference(source)))
            if pairs.contains(where: { $0.value > grounded[$0.key, default: 0] }) { return true }
        }
        for i in originalWords.indices.dropLast() where originalWords[i] == originalWords[i + 1] {
            let word = originalWords[i]
            guard pairs[word, default: 0] < originalPairs[word, default: 0] else { continue }
            if EnglishProse.meaningfulDoubles.contains(String(word)) { return true }
            if word == "be", source.localizedCaseInsensitiveContains("be, be") { return true }
            if word.hasSuffix("s"), EnglishProse.isPartitive(in: originalWords, before: i) { return true }
        }
        // A model can echo its entire answer once and still fit the budget.
        if tokens.count >= 6, tokens.count.isMultiple(of: 2),
           tokens.prefix(tokens.count / 2).elementsEqual(tokens.suffix(tokens.count / 2)),
           tokens.count > originalWords.count {
            return true
        }
        // A speaker may genuinely start several sentences the same way.
        // Only reject a loop if it repeats more than the source did.
        let repeated = counts(in: tokens).filter { $0.value >= 4 }
        guard !repeated.isEmpty else { return false }
        let original = counts(in: originalWords)
        return repeated.contains { $0.value > original[$0.key, default: 0] }
    }

    private func protectedContentIsGrounded(source: String, output: String) -> Bool {
        guard EnglishProse.preservesPredicate(source: source, output: output),
              EnglishProse.preservesQuotations(source: source, output: output) else { return false }
        // Deliberate parallel phrasing ("business is business is business")
        // can look like a model echo. Preserve the speaker's own repetitions.
        if let phrase = source.range(
            of: #"(?i)\b(\p{L}+) ((?:is|are|was|were) (?:(?:a|an|the) )?)\1 \2\1\b"#,
            options: .regularExpression
        ), !output.localizedCaseInsensitiveContains(String(source[phrase])) {
            return false
        }
        let literals = EnglishProse.literalHesitations(in: source)
        if !literals.isEmpty, literals != EnglishProse.literalHesitations(in: output) {
            return false
        }
        let sourceProtected = protectedSpans(in: source)
        guard sourceProtected.allSatisfy(output.contains) else { return false }

        let sourceCanonical = spokenAddressCanonical(source)
        for span in protectedSpans(in: output) where !source.contains(span) {
            guard sourceCanonical.contains(addressCanonical(span)) else { return false }
        }
        return true
    }

    private func protectedSpans(in text: String) -> [String] {
        var result: [String] = []
        var backtickStart: String.Index?
        for index in text.indices where text[index] == "`" {
            if let start = backtickStart {
                result.append(String(text[start...index]))
                backtickStart = nil
            } else {
                backtickStart = index
            }
        }
        for token in text.split(whereSeparator: { $0.isWhitespace }) {
            let value = String(token).trimmingCharacters(in: CharacterSet(charactersIn: ",;()[]{}<>\"'"))
            if value.contains("://") || (value.contains("@") && value.contains(".")) {
                result.append(value)
            }
        }
        return result
    }

    private func spokenAddressCanonical(_ text: String) -> String {
        let substitutions = [
            "at": "@", "dot": ".", "dash": "-", "hyphen": "-",
            "underscore": "_", "slash": "/", "colon": ":",
            "zero": "0", "one": "1", "two": "2", "three": "3",
            "four": "4", "five": "5", "six": "6", "seven": "7",
            "eight": "8", "nine": "9",
        ]
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        return words.map { substitutions[String($0)] ?? String($0) }.joined()
    }

    private func addressCanonical(_ text: String) -> String {
        text.lowercased().unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0)
                || "@./:-_".unicodeScalars.contains($0)
        }.map(String.init).joined()
    }
}
