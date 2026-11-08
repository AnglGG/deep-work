import Foundation

/// Lowercased text without accents whose UTF-16 offsets match the original, so regex ranges found on the
/// folded copy can be removed from the original. A character whose folding changes length is kept as is.
func fold(_ text: String) -> String {
    var result = ""
    for character in text {
        let original = String(character)
        let folded = original.folding(options: .diacriticInsensitive, locale: nil).lowercased()
        result += folded.utf16.count == original.utf16.count ? folded : original
    }
    return result
}

/// Matches on the folded text, remembering what was recognised so the rest becomes the title.
struct CaptureScan {
    let original: NSString
    let folded: NSString
    private(set) var consumed: [NSRange] = []

    init(_ text: String) { original = text as NSString; folded = fold(text) as NSString }

    /// Matches that do not overlap anything already recognised, in reading order.
    func matches(_ regex: NSRegularExpression) -> [NSTextCheckingResult] {
        regex.matches(in: folded as String, range: NSRange(location: 0, length: folded.length)).filter { match in
            !consumed.contains { NSIntersectionRange($0, match.range).length > 0 }
        }
    }

    func group(_ match: NSTextCheckingResult, _ index: Int) -> String? {
        let range = match.range(at: index)
        return range.location == NSNotFound ? nil : folded.substring(with: range)
    }

    mutating func consume(_ range: NSRange) { consumed.append(range) }

    /// The original text without the recognised parts, without connectors left hanging at its ends.
    var remainder: String {
        var characters = Array((original as String).utf16)
        for range in consumed { for index in range.location..<NSMaxRange(range) { characters[index] = 32 } }
        var words = (String(utf16CodeUnits: characters, count: characters.count))
            .split(whereSeparator: \.isWhitespace).map(String.init)
        let connectors: Set<String> = ["el", "a", "para", "de", "y", "en", "durante", "los", "las", "la", "cada", "sobre", "desde", "hasta", "al"]
        let punctuation = CharacterSet(charactersIn: ",;:-–·")
        while let last = words.last, connectors.contains(fold(last)) || last.trimmingCharacters(in: punctuation).isEmpty { words.removeLast() }
        while let first = words.first, ["y", "e"].contains(fold(first)) || first.trimmingCharacters(in: punctuation).isEmpty { words.removeFirst() }
        if let last = words.last { words[words.count - 1] = last.trimmingCharacters(in: CharacterSet(charactersIn: ",;:-–·")) }
        return words.joined(separator: " ")
    }
}

extension NSRegularExpression {
    convenience init(_ pattern: String) { try! self.init(pattern: pattern, options: []) }
}
