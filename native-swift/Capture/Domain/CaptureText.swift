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

/// `text` in composed form without the blanks around it, and where each of its UTF-16 units starts in `text`: the ranges
/// the parser understood go back to the field exactly as it was typed (decomposed accents, leading spaces).
struct CaptureInput {
    let text: String
    private let origins: [Int]
    init(_ raw: String) {
        var units: [(String, Int, Int)] = [], offset = 0
        for character in raw {
            let original = String(character), length = original.utf16.count
            units.append((original.precomposedStringWithCanonicalMapping, offset, length)); offset += length
        }
        func blank(_ unit: (String, Int, Int)) -> Bool { unit.0.allSatisfy(\.isWhitespace) }
        while let last = units.last, blank(last) { units.removeLast() }
        while let first = units.first, blank(first) { units.removeFirst() }
        text = units.map(\.0).joined()
        var origins: [Int] = []
        for (composed, start, length) in units {
            let count = composed.utf16.count
            origins += (0..<count).map { start + min($0, length - 1) }
        }
        origins.append(units.last.map { $0.1 + $0.2 } ?? 0)
        self.origins = origins
    }
    func original(_ range: NSRange) -> NSRange {
        let start = origins[min(range.location, origins.count - 1)], end = origins[min(NSMaxRange(range), origins.count - 1)]
        return NSRange(location: start, length: max(0, end - start))
    }
}

/// Matches on the folded text, remembering what was recognised so the rest becomes the title.
struct CaptureScan {
    let original: NSString
    let folded: NSString
    private(set) var consumed: [NSRange] = []

    /// Text between quotes is a name: nothing is read inside it.
    private let quoted: [NSRange]
    private static let quotes = NSRegularExpression("«[^»]*»|“[^”]*”|\"[^\"]*\"")

    init(_ text: String) {
        original = text as NSString; folded = fold(text) as NSString
        quoted = Self.quotes.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map(\.range)
    }

    /// Matches that do not overlap anything already recognised, in reading order.
    func matches(_ regex: NSRegularExpression) -> [NSTextCheckingResult] {
        regex.matches(in: folded as String, range: NSRange(location: 0, length: folded.length)).filter { match in
            !(consumed + quoted).contains { NSIntersectionRange($0, match.range).length > 0 }
        }
    }

    func group(_ match: NSTextCheckingResult, _ index: Int) -> String? {
        let range = match.range(at: index)
        return range.location == NSNotFound ? nil : folded.substring(with: range)
    }

    mutating func consume(_ range: NSRange) { consumed.append(range) }
    /// The word right before `range` («» at the start, or after punctuation).
    func word(before range: NSRange) -> String {
        guard let found = previousWord(before: range) else { return "" }
        return folded.substring(with: found).trimmingCharacters(in: .whitespaces)
    }
    /// That word with the blank after it.
    func previousWord(before range: NSRange) -> NSRange? {
        let head = NSRange(location: 0, length: range.location)
        return Self.lastWord.firstMatch(in: folded as String, range: head)?.range
    }
    private static let lastWord = NSRegularExpression("[\\p{L}\\p{N}]+\\s+$")
    /// Whether what follows is a plural noun, so the number before it counts things («a las 5 personas»).
    func startsNoun(after range: NSRange) -> Bool {
        let tail = NSRange(location: NSMaxRange(range), length: folded.length - NSMaxRange(range))
        guard let match = Self.nextWord.firstMatch(in: folded as String, range: tail),
              !consumed.contains(where: { NSIntersectionRange($0, match.range(at: 1)).length > 0 }) else { return false }
        let word = folded.substring(with: match.range(at: 1))
        return word.count > 3 && word.hasSuffix("s") && !["lunes", "martes", "miercoles", "jueves", "viernes", "unos", "unas", "tres", "seis", "todos", "todas", "menos", "nuestros", "vamos"].contains(word)
    }
    private static let nextWord = NSRegularExpression("^\\s+(\\p{L}+)")
    /// What was recognised, without the blanks at its ends, in reading order.
    var understood: [NSRange] {
        consumed.map { range in
            var range = range
            while range.length > 0, original.character(at: NSMaxRange(range) - 1) == 32 { range.length -= 1 }
            while range.length > 0, original.character(at: range.location) == 32 { range.location += 1; range.length -= 1 }
            return range
        }.filter { $0.length > 0 }.sorted { $0.location < $1.location }
    }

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
        // A comma left alone, what was before it taken, goes back to its word.
        return words.reduce(into: "") { text, word in text += (text.isEmpty || !consumed.isEmpty && (word == "," || word == ";") ? "" : " ") + word }
    }
}

extension NSRegularExpression {
    convenience init(_ pattern: String) { try! self.init(pattern: pattern, options: []) }
}
