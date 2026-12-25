import Foundation

public enum Match {
    /// How well `query` fits `name`, or nil if it doesn't. Higher is better, up to 100.
    public static func score(_ query: String, in name: String) -> Int? {
        let query = fold(query).filter { !$0.isWhitespace }, folded = fold(name)
        guard !query.isEmpty else { return nil }
        let compact = folded.filter { !$0.isWhitespace }
        if compact == query { return 100 }
        if compact.hasPrefix(query) { return 90 }

        let words = words(in: name)
        // "code" finds Visual Studio Code, and "studio code" does too.
        for start in words.indices.dropFirst() where words[start...].joined().hasPrefix(query) { return 80 }
        // "vsc" finds Visual Studio Code.
        if query.count > 1, String(words.compactMap(\.first)).hasPrefix(query) { return 75 }
        if query.count > 1, compact.contains(query) { return 60 }
        return scattered(query, in: words)
    }

    /// Letters in order but spread out, as in "chrm" for Chrome. The first must start a word.
    private static func scattered(_ query: String, in words: [String]) -> Int? {
        guard query.count > 2 else { return nil }
        for start in words.indices {
            let text = words[start...].joined()
            guard text.first == query.first else { continue }
            var rest = Substring(query)
            var span = 0
            for character in text {
                span += 1
                if character == rest.first { rest.removeFirst() }
                if rest.isEmpty { break }
            }
            // Widely spread letters are more likely a coincidence.
            if rest.isEmpty, span <= query.count * 3 { return 40 - min(span - query.count, 20) }
        }
        return nil
    }

    /// Splits on spaces, punctuation and inner capitals, as in "TextEdit".
    private static func words(in name: String) -> [String] {
        var words: [String] = []
        var current = ""
        var previous: Character = " "
        for character in name {
            let startsWord = character.isUppercase && previous.isLowercase
            if !(character.isLetter || character.isNumber) || startsWord {
                if !current.isEmpty { words.append(fold(current)) }
                current = ""
            }
            if character.isLetter || character.isNumber { current.append(character) }
            previous = character
        }
        if !current.isEmpty { words.append(fold(current)) }
        return words
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
