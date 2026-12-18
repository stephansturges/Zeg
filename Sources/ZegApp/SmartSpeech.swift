import Foundation

/// Derive editing instructions from direct speech only. The original transcript
/// is never edited. This guard runs only after generation.
struct SmartSpeech {
    private static let number = "(?:\\d+(?:[.]\\d+)?|(?:(?:(?:one|two|three|four|five|six|seven|eight|nine)|a) hundred(?: (?:and )?(?:(?:twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)(?:[ -](?:one|two|three|four|five|six|seven|eight|nine))?|(?:ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen)|(?:one|two|three|four|five|six|seven|eight|nine)))?|(?:(?:twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)(?:[ -](?:one|two|three|four|five|six|seven|eight|nine))?|(?:ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen)|(?:one|two|three|four|five|six|seven|eight|nine))|zero))"

    // Compact can spell a number while the editor writes the same value
    // with digits. Match only whole English cardinals in our 0...999 grammar.
    // These comparison keys never change the prompt, original or draft.
    static func comparingCardinals(_ text: String) -> String {
        text.sub(#"\b\#(number)\b"#) { hit in
            let words = hit[0].lowercased().split { $0 == " " || $0 == "-" }
            guard words.count > 1, !hit.after.has(#"^ (?:hundred|thousand|million|billion|point)\b"#),
                  !hit.before.has(#"\b(?:minus|negative|point) $"#) else { return hit[0] }
            var value = 0
            for word in words {
                switch word {
                case "and": continue
                case "a": value = 1
                case "hundred": value *= 100
                default:
                    guard let n = Int(SmartText.numberKey(String(word))) else { return hit[0] }
                    value += n
                }
            }
            return String(value)
        }
    }

    let source: String
    private let numbered: [String]
    private let correctedNumber: Bool
    var isList: Bool { !numbered.isEmpty }

    init(_ raw: String) {
        let message = Self.afterRestart(raw)
        let active = Self.applyNumberCorrection(message)
        correctedNumber = active != message
        guard let items = Self.items(in: active, dictated: true) else {
            source = active
            numbered = []
            return
        }
        numbered = items
        source = Self.render(items)
    }

    // Both recognizers can split "number sixteen. Sorry, sixty." at the
    // correction. Give the editor one unambiguous identifier in either form.
    // Never guess from a bare pair of quantities or edit reported dialogue.
    private static func applyNumberCorrection(_ message: String) -> String {
        guard message.has(#"\b(?:sorry|I meant|make that)\b"#),
              !message.has(#"["“”«»]|\b(?:verbatim|example|phrase|dialogue|quote|exact words)\b"#)
        else { return message }
        let number = Self.number
        let pattern = #"\b(number|room|gate|platform|page) \#(number)[,.!]\s+(?:sorry[, ]+(?:(?:I meant|make that)[, ]+)?|(?:I meant|make that)[, ]+)(\#(number))(?=[,.!](?:\s|$)|$)"#
        return message.sub(pattern) { match in
            guard !match.before.has(#"\b(?:says?|said|reads?|told|asked|wrote|quoted|called|spelling)\b"#),
                  !match.after.has(#"^[,.!]\s+(?:if|unless|or|maybe|except|not|sorry|actually|make that)\b"#)
            else { return match[0] }
            return match[1] + " " + match[2]
        }
    }

    private static func afterRestart(_ raw: String) -> String {
        // Require two independent signals and a new message. A bare "start
        // over" can be about a project, and commands in a quote are content.
        let reset = #"(?:\A|(?<=[.!?])\s+)(?:(?:well|okay|ok|um+|uh+|actually|wait|no|so)[, ]+)*(?:(?:please|let['’]s|let us) )?(?:remove|forget|discard|scratch|delete|erase|ignore) (?:everything|all of (?:that|this)|the (?:whole|entire) (?:draft|message|email))(?:(?: that)? I(?:['’]ve| have)?(?: just)? (?:said|dictated|written|typed)(?: so far)?)?[, .!]+(?:(?:and|then) )?(?:(?:let['’]s|let us) )?(?:start (?:again|over|from scratch)|restart)[.,!:— ]+\s*(?=\S)"#
        for cue in raw.hits(reset).reversed() {
            let before = cue.before
            guard !before.has(#"[\"“”«»]|\b(?:quote|quotation|verbatim|dialogue|literally|exact words|command|example|phrase)\b|\b(?:says?|said|reads?|wrote|asked|told)(?: the following)?[.!?, ]*$"#),
                  !cue.after.has(#"^(?:if|unless|when|maybe|except|or|provided|as long as|was what|is what)\b"#)
            else { continue }
            return cue.after.smartTrim
        }
        return raw
    }

    private static let lead = #"\A\s*(?:(?:well|okay|ok|um+|uh+|so|now|please)[, ]+)*(?:(?:let['’]s|let us|can you|could you|please) )?(?:(?:make|put|turn|format|write)(?: (?:this|that|it|the following))?(?: (?:in|into|as))? (?:a |an )?(?:numbered |ordered |to.do )?list|(?:numbered )?list)[.,:!—\s]+(?=\S)"#
    private static let labels = ["one","two","three","four","five","six","seven","eight","nine","ten","eleven","twelve"]
    private static let ordinals = ["first","second","third","fourth","fifth","sixth","seventh","eighth","ninth","tenth","eleventh","twelfth"]
    private static let marker = #"(?:\A|(?<=[.!?:;,])\s+|\n+|(?<=\w)\s+(?=(?:three|four|five|six|seven|eight|nine|ten|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|[3-9])[,):]\s))(?:(?:item(?: number)?|number|point) )?(\d{1,2}|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|eleventh|twelfth)(?:[.),:;]| +[-–—])\s+(?=\S)"#

    private static func items(in input: String, dictated: Bool) -> [String]? {
        let lead = input.hits(Self.lead).first
        let body = lead?.after ?? input.smartTrim
        guard !dictated || lead != nil || body.has(#"^(?:1[.)]|(?:item|number|point) (?:one|1)\b)"#) else { return nil }
        guard !body.has(#"[\"“”«»]|\b(?:verbatim|dialogue|exact words|quote)\b"#) else { return nil }
        let markers = body.hits(marker)
        guard (2...40).contains(markers.count), markers[0].before.isEmpty else { return nil }
        var result: [String] = []
        for (i, mark) in markers.enumerated() {
            let token = mark[1].lowercased()
            let spelled = labels.firstIndex(of: token) ?? ordinals.firstIndex(of: token)
            guard (Int(token) ?? spelled.map { $0 + 1 }) == i + 1 else { return nil }
            let end = i+1 == markers.count ? body.endIndex : markers[i+1].range.lowerBound
            let part = String(body[mark.range.upperBound..<end]).smartTrim
            guard !part.isEmpty else { return nil }
            // Speech recognition sometimes drops the boundary before a
            // marker. Only accept that form after two consecutive markers.
            let boundary = i + 1 < markers.count ? markers[i+1] : nil
            let missingStop = boundary != nil && !part.has(#"[.!?:;,]$"#)
            guard !missingStop || (i >= 1 && part.wordCount >= 3 && !part.has(#"\b(?:number|at|by|from|to|until|between|room|page|version|chapter|step)\s*$"#)) else { return nil }
            if boundary != nil && part.has(#"[,;]$"#) {
                result.append(String(part.dropLast()) + ".")
            } else {
                result.append(part + (missingStop ? "." : ""))
            }
        }
        return result
    }

    private static func render(_ items: [String]) -> String {
        items.enumerated().map { "\($0.offset + 1). \($0.element.smartCapital)" }.joined(separator: "\n")
    }

    /// The model may polish prose inside an item. An extra number, an omitted
    /// item or a changed condition must not silently become the user's list.
    func validated(_ output: SmartText.Output, previous: String?) -> SmartText.Output {
        if correctedNumber, SmartText.figures(output.text) != SmartText.figures(source) {
            return .init(text: previous ?? source, warning: "Kept your spoken correction. Check the numbers.")
        }
        guard isList else { return output }
        let fallback = SmartText.Output(text: previous ?? source, warning: "Kept your numbered items. Check the wording.")
        guard let parts = Self.items(in: output.text, dictated: false), parts.count == numbered.count else {
            return fallback
        }
        for (old, new) in zip(numbered, parts) {
            let words = Set(old.smartWords.filter { $0.count > 3 })
            let cues = #"\b(?:if|unless|only|except|without|never|not|no|before|after|until)\b|n['’]t\b"#
            guard SmartText.figures(old) == SmartText.figures(new),
                  old.hits(cues).map({ $0[0].lowercased() }) == new.hits(cues).map({ $0[0].lowercased() }),
                  words.isEmpty || !words.isDisjoint(with: new.smartWords) else { return fallback }
        }
        return .init(text: Self.render(parts), warning: output.warning)
    }
}
