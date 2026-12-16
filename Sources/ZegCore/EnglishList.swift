import Foundation
import NaturalLanguage

enum EnglishList {
    /// Sometimes S1 returns the whole enumeration as one sentence. Only lay
    /// it out when both the dictation and the accepted result agree on it.
    static func layout(_ text: String, source: Substring) -> String {
        let line = text.hasSuffix(".") ? text.dropLast() : text[...]
        let spoken = source.hasSuffix(".") ? source.dropLast() : source
        guard line.contains(", and "), line.lowercased() == spoken.lowercased() else { return text }

        var items = line.components(separatedBy: ", ")
        guard items.count >= 3, let last = items.last, last.hasPrefix("and ") else { return text }
        items[items.count - 1] = String(last.dropFirst(4))
        // Keep existing bullets, quotes, addresses, numbers and punctuation
        // intact. A comma by itself is insufficient evidence of an item.
        guard items.allSatisfy({ item in
            item.first?.isLetter == true && item.allSatisfy { $0.isLetter || $0 == " " }
        }) else { return text }

        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        var tasks = true
        var nouns = true
        for item in items {
            let range = item.startIndex..<item.endIndex
            tagger.string = item
            tagger.setLanguage(.english, range: range)
            let tags = tagger.tags(in: range, unit: .word, scheme: .lexicalClass, options: .omitWhitespace)
                .map(\.0)
            // Some imperatives, such as “book the tickets”, start with a
            // word that also has a noun reading.
            let action = tags.first == .verb || (tags.first == .noun && tags.dropFirst().first == .determiner)
            tasks = tasks && action && !tags.dropFirst().contains(.verb) && !tags.contains(.conjunction)
            nouns = nouns && tags.contains(.noun) && tags.allSatisfy {
                $0 == .noun || $0 == .adjective || $0 == .determiner
            }
            guard tasks || nouns else { return text }
        }

        return items.map { item in
            let title = item.prefix(2).allSatisfy(\.isLowercase)
                ? item.prefix(1).uppercased() + item.dropFirst() : item
            return "- " + title
        }.joined(separator: "\n")
    }
}
