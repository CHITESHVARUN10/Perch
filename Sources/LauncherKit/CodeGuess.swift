import Foundation

public enum CodeGuess {
    /// Whether text looks like code or terminal output, which reads better in a fixed-width font.
    public static func isCode(_ text: String) -> Bool {
        let lines = text.prefix(4000).split(whereSeparator: \.isNewline).prefix(60).map(String.init)
            .filter { $0.contains { !$0.isWhitespace } }
        guard lines.count > 1 else { return false }
        let codeLike = lines.filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return line.hasPrefix("    ") || line.hasPrefix("\t") || [";", "{", "}", ")", "=>", "\\"].contains(where: trimmed.hasSuffix)
                || ["//", "#!", "$ ", "git ", "npm ", "cd ", "sudo ", "brew ", "<", "import ", "func ", "def ", "let ", "const ", "var "].contains(where: trimmed.hasPrefix)
        }
        return codeLike.count * 2 >= lines.count
    }
}
