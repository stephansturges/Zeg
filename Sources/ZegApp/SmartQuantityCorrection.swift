import Foundation

/// A speaker can revise a quantity after mentioning somebody else's.
/// Verify one substitution against the whole draft, using only the words
/// actually spoken. The check never writes or edits the transcript.
enum SmartQuantityCorrection {
    static func retiredFigure(
        source: String, draft: String, before: [String], after: [String]
    ) throws -> String? {
        guard source != draft, !before.isEmpty, before.count > 1 || before != after,
              before.allSatisfy({ $0.allSatisfy(\.isNumber) && !$0.hasPrefix("0") })
        else { return nil }

        let spoken = Statements(source, equivalents: Set(after))
        let written = Statements(draft, equivalents: Set(before))
        let old = spoken.figures, new = written.figures
        guard old.count >= 2, old.count >= before.count, new.count >= after.count else { return nil }
        if old.count == new.count {
            // Moving a whole sentence is fine. Exchanging just two quantities
            // or two owners in otherwise identical sentences is a conflict.
            if spoken.words != written.words, old.sorted() == new.sorted() {
                if old != new, spoken.maskedWords == written.maskedWords {
                    throw SmartFailure.quantityConflict
                }
                if spoken.frames.sorted() == written.frames.sorted(),
                   spoken.lines.sorted() != written.lines.sorted() {
                    throw SmartFailure.quantityConflict
                }
            }
            return nil
        }
        guard old.count == new.count + 1 else { return nil }
        let replaced = try repeatedStatement(spoken, written) ?? inlineCorrection(spoken, written)
        guard let replaced else { return nil }
        guard !source.has(disputedCorrection) else { throw SmartFailure.quantityConflict }
        guard !source.has(ambiguousContext), !draft.has(layoutCommand) else { return nil }
        return replaced
    }

    /// Keep word boundaries and unit symbols. Use the existing English
    /// cardinal equivalents only for numbers present on the other side.
    private struct Statements {
        let clauses: [[String]]
        let words: [String]
        let figures: [String]
        var lines: [String] { clauses.map { $0.joined(separator: " ") } }
        var maskedWords: [String] { words.map(Self.mask) }
        var frames: [String] { clauses.map { $0.map(Self.mask).joined(separator: " ") } }

        private static func mask(_ word: String) -> String { word.allSatisfy(\.isNumber) ? "#" : word }

        init(_ text: String, equivalents: Set<String>) {
            clauses = text.lowercased().replacingOccurrences(of: "’", with: "'")
                .split { ".!?;\n".contains($0) }
                .map { clause in
                    clause.split { $0.isWhitespace || $0 == "," || $0 == ":" }.map { token in
                        let word = String(token)
                        let key = SmartText.numberKey(word)
                        return equivalents.contains(key) ? key : word
                    }
                }
                .filter { !$0.isEmpty }
            words = clauses.flatMap { $0 }
            figures = words.filter { $0.allSatisfy(\.isNumber) }
        }
    }

    /// Index earlier statements by all their words except the figure. A
    /// repair can only replace the figure in a single matching statement.
    private static func repeatedStatement(_ spoken: Statements, _ written: Statements) throws -> String? {
        let statements = spoken.clauses
        let figures = Set(spoken.figures)
        let slots = statements.indices.filter { !figures.isDisjoint(with: statements[$0]) }
        guard slots.count == spoken.figures.count else { return nil }

        func matches(_ original: Int, replacing range: ClosedRange<Int>, with value: String) -> Bool {
            var expected = statements
            guard let amount = expected[original].firstIndex(where: figures.contains) else { return false }
            expected[original][amount] = value
            expected.removeSubrange(range)
            return expected.joined().elementsEqual(written.words)
        }

        var seen: [[String]: [Int]] = [:]
        for (index, slot) in slots.enumerated() {
            var key = statements[slot]
            let value = spoken.figures[index]
            guard let amount = key.firstIndex(of: value) else { return nil }

            // A bare "I meant 9" must be a complete statement immediately
            // after the one it corrects, with no intervening figures.
            if index > 0, slots[index - 1] + 1 == slot, amount == key.count - 1,
               directCorrections.contains(key.dropLast().joined(separator: " ")),
               matches(slot - 1, replacing: slot...slot, with: value) {
                return spoken.figures[index - 1]
            }

            // The repair cue may be inline or in the preceding sentence.
            key[amount] = "#"
            if amount >= 1, slot > 0 {
                for start in 0...min(amount - 1, maxCueWords) {
                    guard let prior = seen[Array(key.dropFirst(start))] else { continue }
                    let from = start == 0 ? slot - 1 : slot
                    let cue = start == 0 ? statements[from] : Array(key.prefix(start))
                    guard from > slots[prior[0]], isCorrection(cue) else { continue }
                    guard prior.count == 1, matches(slots[prior[0]], replacing: from...slot, with: value)
                    else { throw SmartFailure.quantityConflict }
                    return spoken.figures[prior[0]]
                }
            }
            seen[key, default: []].append(index)
        }
        return nil
    }

    /// Without clear sentence breaks or with shorthand, locate the one
    /// replaced amount and the one removed span. Verify both independently.
    private static func inlineCorrection(_ spoken: Statements, _ written: Statements) throws -> String? {
        let words = spoken.words, output = written.words
        let before = spoken.figures, after = written.figures
        let retained = Set(after)
        guard Set(before).count == before.count,
              let i = before.firstIndex(where: { !retained.contains($0) }), i < after.count,
              let j = before.firstIndex(of: after[i]), j > i,
              let at = words.firstIndex(of: before[i]),
              let repeated = words.firstIndex(of: after[i]),
              words.count > output.count else { return nil }

        var edited = words
        edited[at] = after[i]
        var start = 0
        while start < output.count && edited[start] == output[start] { start += 1 }
        let end = start + (edited.count - output.count)
        guard start > at, start <= repeated, repeated < end,
              edited[end...].elementsEqual(output[start...]) else { return nil }

        let removed = Array(words[start..<end])
        if let name = namedOwner(removed) {
            guard words[..<start].filter({ $0 == name }).count == 1,
                  let original = spoken.clauses.first(where: { $0.contains(before[i]) }),
                  belongs(before[i], to: name, in: original)
            else { throw SmartFailure.quantityConflict }
            return before[i]
        }

        // e.g. "Lee packed 8 cases and Jo packed 6 cases sorry Lee packed 9 cases".
        let number = repeated - start
        guard number >= 3 else { return nil }
        for skip in (1...min(number, maxCueWords)).reversed() where isCorrection(Array(removed.prefix(skip))) {
            guard number >= skip + 2 else { return nil }
            let claim = removed[skip...]
            let left = at - (number - skip)
            let right = left + claim.count
            if left >= 0, right <= start, edited[left..<right].elementsEqual(claim),
               words[..<start].filter({ $0 == claim.first }).count == 1 {
                return before[i]
            }
            // A familiar cue followed by a different owner or item is
            // insufficient, even when the new figure is the next one.
            let repeatedSubject = words[..<at].contains(removed[skip])
            let samePredicate = at > 0 && words[at - 1] == removed[number - 1]
            let shortClaim = number == skip + 2 && removed.count > number + 1
            if i + 1 == j, repeatedSubject || samePredicate || shortClaim {
                throw SmartFailure.quantityConflict
            }
            return nil
        }
        return nil
    }

    private static func namedOwner(_ cue: [String]) -> String? {
        let pattern = #"^(?:(?:uh|um|oh|actually|wait|sorry|please) )*(?:(?:make|set|change) (\p{L}+)'s (?:order|amount|quantity|count)(?: to)? \d+|make (?:that|it) \d+ for (\p{L}+)(?: instead)?)$"#
        guard let hit = cue.joined(separator: " ").hits(pattern).first else { return nil }
        return hit[1].isEmpty ? hit[2] : hit[1]
    }

    private static func belongs(_ value: String, to name: String, in statement: [String]) -> Bool {
        guard let at = statement.firstIndex(of: value), let owner = statement.firstIndex(of: name) else { return false }
        if owner + 2 == at {
            return ["needs", "wants", "ordered", "requested", "takes", "gets"].contains(statement[at - 1])
        }
        guard owner > at + 1, statement[owner - 1] == "for" else { return false }
        return !statement[(at + 1)..<(owner - 1)].contains {
            $0.first?.isNumber == true || ["and", "or", "for", "but"].contains($0)
        }
    }

    private static let disputedCorrection = [
        #"\d[^.!?;\n]*\?"#,
        #"\b(?:ignore|disregard|forget|scratch|cancel|undo) (?:that|this|the last)(?: correction| change)?\b"#,
        #"\b(?:never mind|nevermind|oublie ça|annule cette correction|vergiss das|laat maar)\b"#
    ].joined(separator: "|")

    private static let ambiguousContext = [
        #"["“”«»„‘]"#,
        #"\b(?:verbatim|quote|dialogue|said|wrote|says|reads|a dit|disait|sagte|zei)\b"#,
        #"\b(?:ignore|disregard|forget|scratch|cancel|undo|never mind|nevermind|oublie|annule|annulez|vergiss|zurücknehmen|laat maar|vergeet)\b"#,
        #"\b(?:tenzij|unless|only if|seulement si|nur wenn|alleen als)\b"#
    ].joined(separator: "|")

    // Keep checking mixed instructions conservatively. Copying a spoken
    // formatting instruction verbatim can be a second, unresolved edit.
    private static let layoutCommand = #"\b(?:"# + [
        "new (?:line|paragraph)|à la ligne|nouvelle ligne|nouveau paragraphe|neue zeile|neuer absatz",
        "(?:nieuwe|volgende) regel|nieuwe alinea|nueva línea|nuevo párrafo|a capo|nova linha|nowy wiersz",
        "ny linje|nästa rad|uudelle riville|uuele reale|rândul următor|нов ред|новую строку|άλλαξε γραμμή|novi red|novo vrstico"
    ].joined(separator: "|") + #")\b"#

    // A standalone "I meant <number>" directly following a quantity.
    private static let directCorrections: Set<String> = [
        "sorry i meant", "i meant", "pardon je voulais dire", "je voulais dire",
        "entschuldige ich meinte", "ich meinte", "sorry ik bedoelde", "ik bedoelde",
        "perdón quería decir", "quería decir", "scusa volevo dire", "volevo dire",
        "przepraszam chodziło mi o", "desculpa queria dizer", "undskyld jeg mente",
        "förlåt jag menade", "anteeksi tarkoitin", "vabandust mõtlesin", "scuze voiam să spun",
        "извинявай имах предвид", "извини я имею в виду", "συγγνώμη εννοούσα",
        "oprosti zapravo", "oprosti pravzaprav"
    ]

    private static let maxCueWords = 12

    // Descriptions of a repair, never names, objects or expected quantities.
    // The entire span must be a cue. "Sorry about the delay" isn't one.
    private static let filler = try! NSRegularExpression(pattern: #"^(?:(?:"# + [
        "uh+|um+|oh|ah|o|eh|euh+|äh|wait|actually|no|sorry|just|hang on|hold on",
        "pardon|attends|en fait|un instant|non|moment|ach|nee|nein|warte kurz",
        "entschuldig(?:e|ung)|ho even|wacht(?: eens)?|even|ja"
    ].joined(separator: "|") + #") )+"#)
    private static let correction = try! NSRegularExpression(pattern: #"^(?:"# + [
        // English
        "sorry|i mean(?:t)?|make that|(?:a )?(?:quick |small )?correction|my mistake",
        "i (?:meant|mean) to say|i was wrong|i got (?:that|it|the number) wrong",
        "(?:(?:i (?:need|want) to|let me) )?(?:correct|fix|change) (?:just )?" +
            "(?:that|this|one|the|a)(?: of those| (?:number|amount|figure|total|count|thing))?",
        "one of (?:those|the|these) (?:numbers|amounts|figures|totals|counts) is (?:off|wrong)",
        #"i(?:'ve| have)? misread (?:it|that|the \w+)"#,
        // French
        "pardon|désolé(?:e)?|je (?:me corrige|corrige|rectifie|voulais dire|veux dire)",
        #"je me suis trompé(?:e)?(?: (?:sur|de) un(?:e)? \w+)?|(?:une? )?(?:petite )?(?:correction|rectification)"#,
        "il y a une? (?:quantité|chiffre|nombre|montant) à (?:corriger|rectifier)",
        #"j'ai lu (?:le mauvais|la mauvaise) \w+|je reprends (?:un des|le|la) (?:numéros?|chiffres?|montants?)"#,
        // German
        "ich mein(?:e|te)|ich korrigiere mich|ich habe mich (?:verlesen|geirrt|vertan)",
        "eine? (?:zahl|nummer|angabe) (?:stimmt (?:da )?nicht|ist falsch)",
        "(?:da )?muss ich eine? (?:zahl|nummer|angabe) ändern|(?:eine )?(?:kleine )?korrektur(?: noch)?",
        // Dutch
        "ik bedoel(?:de)?|ik heb me vergist|ik lees (?:het|dat) verkeerd|(?:een )?correctie",
        "(?:een|één) (?:aantal|getal|nummer) klopt niet",
        "ik (?:wil|moet) (?:nog )?(?:een|één) (?:nummer|getal|ding) (?:verbeteren|rechtzetten)"
    ].joined(separator: "|") + #")$"#)

    private static func isCorrection(_ tokens: [String]) -> Bool {
        guard !tokens.isEmpty, tokens.count <= maxCueWords else { return false }
        let phrase = tokens.joined(separator: " ")
        let cue = filler.stringByReplacingMatches(in: phrase, range: NSRange(phrase.startIndex..., in: phrase), withTemplate: "")
        return correction.firstMatch(in: cue, range: NSRange(cue.startIndex..., in: cue)) != nil
    }
}
