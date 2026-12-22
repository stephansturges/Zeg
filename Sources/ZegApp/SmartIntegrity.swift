import Foundation
import ZegCore

/// Check only the finished draft. Never feed an English pre-edit, a language
/// label, or a previous answer into the multilingual model. These checks are
/// tripwires. Hard failures leave the original available to copy. Warnings
/// accompany the inserted draft.
enum SmartIntegrity {
    static func review(_ answer: String, source: String) throws -> SmartText.Output {
        let draft = answer.smartTrim
        guard !draft.isEmpty, !SmartText.unsafeMarkup(draft),
              draft.utf8.count < max(240, source.utf8.count * 2),
              draft.wordCount <= max(12, source.wordCount * 2) else { throw SmartFailure.unsupported }
        guard !TranscriptFidelity.dropsNamedPause(in: draft, source: source) else { throw SmartFailure.literal }
        let originalWords = source.smartWords
        let draftWords = draft.smartWords
        if originalWords.count >= 5 {
            guard !draftWords.isEmpty else { throw SmartFailure.unsupported }
            let common = Set(draftWords).intersection(originalWords)
            guard !common.isEmpty, common.count * 2 >= Set(draftWords).count else { throw SmartFailure.unsupported }
        }

        // Rewriting quotation marks is fine. Altering the quoted words is not.
        let quoted = #""([^"\n]+)"|„([^“”\n]+)[“”]|“([^”\n]+)”|«([^»\n]+)»|»([^«\n]+)«"#
        for match in source.hits(quoted) {
            let text = (1...5).map { match[$0].smartTrim }.first { !$0.isEmpty } ?? ""
            if !text.isEmpty && !draft.contains(text) { throw SmartFailure.literal }
        }
        let salutation = #"^\s*(?:dear|hi|hello|hey|bonjour|salut|cher|chère|hallo|liebe|lieber|beste|hoi|dag)[ \t]+(\p{L}[\p{L}\p{M}]*(?:[’'.-]\p{L}[\p{L}\p{M}]*)*)"#
        if let before = source.hits(salutation).first?[1],
           let after = draft.hits(salutation).first?[1],
           before.lowercased() != after.lowercased(), !source.has(Self.restart) {
            throw SmartFailure.recipient
        }

        // Check a known English number correction or explicitly numbered list
        // locally, after decoding. Do not recast dates or prose as list items.
        let speech = SmartSpeech(source)
        let result = speech.validated(.init(text: draft, warning: nil), previous: nil)
        if result.warning != nil { return result }
        let proposed = result.text
        let comparable = SmartSpeech.comparingCardinals(source)
        let old = quantities(comparable)
        let candidate = SmartSpeech.comparingCardinals(proposed)
        let new = quantities(candidate)
        let sourceAmounts = Set(old + comparable.smartWords.map(SmartText.numberKey))
        guard new.allSatisfy(sourceAmounts.contains) else { throw SmartFailure.newFigure }

        var equivalents = Set(candidate.smartWords.map(SmartText.numberKey))
        if !speech.isList, speech.source == source,
           let retired = try SmartQuantityCorrection.retiredFigure(
               source: comparable, draft: candidate, before: old, after: new
           ) {
            // Exempt only the verified superseded value. All other figures
            // still go through the ordinary missing-number check.
            equivalents.insert(retired)
        }
        if TranscriptFidelity.missingFigure(in: proposed, source: speech.source, equivalents: equivalents) {
            if let comparison = TranscriptFidelity.correctedComparison(speech.source),
               !TranscriptFidelity.missingFigure(in: comparison, source: speech.source) {
                return .init(text: comparison, warning: "Kept both figures. Check the corrected dates.")
            }
            throw SmartFailure.missingFigure
        }

        var caution: String?
        if old != new {
            caution = "Numbers or their order changed."
        } else if constraints(source) != constraints(proposed) {
            caution = "A condition or negative changed."
        } else if source.wordCount > 16 && proposed.wordCount * 2 < source.wordCount {
            caution = "A large section was removed."
        } else if !names(in: proposed).isSubset(of: Set(originalWords)) {
            caution = "Check names and spellings."
        }
        return .init(text: proposed, warning: caution)
    }

    private static let restart = #"\b(?:start (?:again|over)|recommence|neu an|begin opnieuw|restart)\b"#
    private static func quantities(_ text: String) -> [String] {
        let stripped = text.sub(#"(?m)^[ \t]*\d{1,2}[.)][ \t]+(?=\S)"#) { _ in "" }
        return stripped.hits(#"[-−+]?\d+(?:[.,:/]\d+)*%?"#).map { $0[0].replacingOccurrences(of: "−", with: "-") }
    }

    private static func constraints(_ text: String) -> [String] {
        text.hits(#"\b(?:unless|only|except|never|not|without|if|until|before|after|pas|jamais|sauf|sans|seulement|si|avant|après|nicht|kein(?:e|en|em|er|es)?|nur|niemals|ohne|falls|wenn|niet|geen|nooit|zonder|mits|tenzij|alleen|als|no|non|sin|nunca|nie|не|нет|ei|inte|ikke|nikdy|nein)\b|n['’]t\b"#)
            .map { $0[0].lowercased().replacingOccurrences(of: "’", with: "'") }
    }

    private static func names(in text: String) -> Set<String> {
        Set(text.hits(#"\b\p{Lu}[\p{L}\p{M}]{2,}\b"#, exact: true).map { $0[0].lowercased() })
    }
}
