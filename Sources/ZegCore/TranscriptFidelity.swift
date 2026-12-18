import Foundation

/// Shared post-decode checks. Never change the transcript sent to Smart.
package enum TranscriptFidelity {
    private static let number = try! NSRegularExpression(pattern: #"\d+(?:[.,:/]\d+)*"#)
    private static let listMarker = try! NSRegularExpression(pattern: #"(?m)^[ \t]*\d{1,2}[.)][ \t]+(?=\S)"#)
    private static let correction = try! NSRegularExpression(pattern:
        #"(?i)^[^\d.!?]{0,32}[.!?]?[^\d.!?]{0,16}\b(?:sorry|i meant|make that|pardon|je me corrige|je voulais dire|ich meinte|ich meine|ik bedoel|ik bedoelde)\b[^\d.!?]{0,32}$"#)

    /// A self-correction can retract the preceding value only when a
    /// replacement follows the correction and is still present in the draft.
    static func figures(_ text: String) -> [String] {
        let clean = listMarker.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        return number.matches(in: clean, range: NSRange(clean.startIndex..., in: clean)).compactMap {
            Range($0.range, in: clean).map { String(clean[$0]) }
        }
    }

    package static func missingFigure(in draft: String, source: String, equivalents: Set<String> = []) -> Bool {
        guard source.utf8.contains(where: { (48...57).contains($0) }) else { return false }
        let retained = Set(figures(draft)).union(equivalents)
        let clean = listMarker.stringByReplacingMatches(in: source, range: NSRange(source.startIndex..., in: source), withTemplate: "")
        let spans = number.matches(in: clean, range: NSRange(clean.startIndex..., in: clean)).compactMap { Range($0.range, in: clean) }
        for (index, span) in spans.enumerated() where !retained.contains(String(clean[span])) {
            guard index + 1 < spans.count, retained.contains(String(clean[spans[index + 1]])) else { return true }
            let between = String(clean[span.upperBound..<spans[index + 1].lowerBound])
            guard correction.firstMatch(in: between, range: NSRange(between.startIndex..., in: between)) != nil else { return true }
        }
        return false
    }

    // Only resolve two explicit month references followed immediately by
    // "that was X and Y, respectively". Never infer changes to the quantities.
    private static let pairedDates: NSRegularExpression = {
        let month = #"(?:January|February|March|April|May|June|July|August|September|October|November|December)"#
        return try! NSRegularExpression(pattern:
            #"(?i)\b(\d+ [\p{L} -]{1,48} in )\#(month),? (?:[uU][mh]+,? )?((?:as against|versus|compared (?:to|with)|and|but|vs\.?) \d+ in )\#(month)\.\s+(?:sorry,? )?(?:that was|I meant) (\#(month)) and (\#(month)),? respectively\."#)
    }()

    package static func correctedComparison(_ source: String) -> String? {
        guard source.localizedCaseInsensitiveContains("respectively"),
              source.range(of: #"["“”«»\x60]|\b(?:quote|verbatim|said|says|example)\b"#,
                           options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        let text = pairedDates.stringByReplacingMatches(in: source, range: NSRange(source.startIndex..., in: source),
                                                         withTemplate: "$1$3, $2$4.")
        guard text != source else { return nil }
        return ProseLayout.paragraphs(EnglishProse.repairingHesitations(text))
    }

    private static let namedPause = try! NSRegularExpression(pattern:
        #"(?i)\b(?:le|du|un|ce|son|mon|ton|les|des|ces) +(?:(?:petit|premier|dernier)s? +)?(euh+|heu+|hum)\b"#)

    package static func namesAPause(_ text: String) -> Bool {
        namedPause.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    package static func dropsNamedPause(in draft: String, source: String) -> Bool {
        for match in namedPause.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
            if let range = Range(match.range(at: 1), in: source),
               draft.range(of: #"\b\#(source[range])\b"#, options: [.regularExpression, .caseInsensitive]) == nil {
                return true
            }
        }
        return false
    }
}
