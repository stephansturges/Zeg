import Foundation

struct SmartMatch {
    let source: String
    let result: NSTextCheckingResult
    var range: Range<String.Index> { Range(result.range, in: source)! }
    var before: String { String(source[..<range.lowerBound]) }
    var after: String { String(source[range.upperBound...]) }
    func afterOffset(in value: String) -> String {
        String(value.dropFirst(source.distance(from: source.startIndex, to: range.upperBound)))
    }
    subscript(_ i: Int) -> String {
        guard i < result.numberOfRanges, let r = Range(result.range(at: i), in: source) else { return "" }
        return String(source[r])
    }
}

extension String {
    var smartTrim: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var wordCount: Int { split(whereSeparator: \.isWhitespace).count }
    var smartCapital: String { prefix(1).uppercased() + dropFirst() }
    var smartEscaped: String {
        replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
    var smartWords: [String] {
        lowercased().replacingOccurrences(of: "’", with: "'").hits(#"\w+(?:'\w+)*"#).map { $0[0] }
    }
    func hits(_ pattern: String, exact: Bool = false) -> [SmartMatch] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: exact ? [] : .caseInsensitive) else { return [] }
        return regex.matches(in: self, range: NSRange(startIndex..., in: self)).compactMap {
            guard Range($0.range, in: self) != nil else { return nil }
            return SmartMatch(source: self, result: $0)
        }
    }
    func has(_ pattern: String) -> Bool {
        range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    func sub(_ pattern: String, exact: Bool = false, by transform: (SmartMatch) -> String) -> String {
        var result = self
        for match in hits(pattern, exact: exact).reversed() {
            result.replaceSubrange(match.range, with: transform(match))
        }
        return result
    }
}
