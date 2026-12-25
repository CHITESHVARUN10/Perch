import Foundation

/// Evaluates sums such as `(12 + 8) × 3`, `2^10`, `sqrt 2`, `20% of 500` and `500 + 10%`.
public enum Calculator {
    /// Nil unless `text` is a complete sum. A lone number isn't one.
    public static func evaluate(_ text: String) -> Double? {
        guard text.count <= 200, let tokens = tokenize(text), tokens.count > 1 else { return nil }
        var parser = Parser(tokens: tokens)
        guard let result = parser.sum(), parser.isAtEnd, parser.didCalculate, result.isFinite else { return nil }
        return result
    }

    /// `grouped` adds thousands separators for display.
    public static func format(_ value: Double, grouped: Bool) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        // Twelve digits hide rounding noise such as 0.1 + 0.2 = 0.30000000000000004.
        formatter.usesSignificantDigits = true
        formatter.maximumSignificantDigits = abs(value) >= 1e12 ? 15 : 12
        let size = abs(value)
        formatter.numberStyle = size != 0 && (size >= 1e15 || size < 1e-6) ? .scientific : .decimal
        formatter.usesGroupingSeparator = grouped
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        return formatter.string(from: NSNumber(value: value == 0 ? 0 : value)) ?? String(value)
    }

    private enum Token: Equatable {
        case number(Double)
        case symbol(Character)
        case function(String)
        case of
    }

    private static let functions: [String: @Sendable (Double) -> Double] = [
        "sqrt": { $0.squareRoot() }, "abs": { abs($0) }, "round": { $0.rounded() },
        "sin": { sin($0) }, "cos": { cos($0) }, "tan": { tan($0) }, "ln": { log($0) }, "log": { log10($0) },
    ]

    private static func tokenize(_ text: String) -> [Token]? {
        var tokens: [Token] = []
        let characters = Array(text.lowercased())
        var i = 0
        while i < characters.count {
            let c = characters[i]
            if c.isWhitespace {
                i += 1
            } else if c.isASCII && c.isNumber || c == "." {
                var digits = ""
                while i < characters.count, characters[i].isASCII && characters[i].isNumber || ".,".contains(characters[i]) {
                    if characters[i] != "," { digits.append(characters[i]) }
                    i += 1
                }
                guard let number = Double(digits) else { return nil }
                tokens.append(.number(number))
            } else if c == "x", let last = tokens.last, endsValue(last) {
                tokens.append(.symbol("*"))  // 5x3
                i += 1
            } else if c.isASCII && c.isLetter {
                var word = ""
                while i < characters.count, characters[i].isASCII, characters[i].isLetter {
                    word.append(characters[i])
                    i += 1
                }
                switch word {
                case "pi": tokens.append(.number(.pi))
                case "e": tokens.append(.number(M_E))
                case "of": tokens.append(.of)
                case _ where functions[word] != nil: tokens.append(.function(word))
                default: return nil
                }
            } else {
                switch c {
                case "×", "·": tokens.append(.symbol("*"))
                case "÷": tokens.append(.symbol("/"))
                case "−", "–": tokens.append(.symbol("-"))
                case "π": tokens.append(.number(.pi))
                case "√": tokens.append(.function("sqrt"))
                case "+", "-", "*", "/", "^", "%", "(", ")": tokens.append(.symbol(c))
                default: return nil
                }
                i += 1
            }
        }
        return tokens
    }

    private static func endsValue(_ token: Token) -> Bool {
        switch token {
        case .number, .symbol(")"), .symbol("%"): true
        default: false
        }
    }

    private struct Parser {
        let tokens: [Token]
        var position = 0
        /// Set once anything beyond a plain number has been worked out.
        var didCalculate = false
        /// The last value read was a bare percentage, as in "+ 10%".
        private var isPercentage = false

        init(tokens: [Token]) { self.tokens = tokens }

        var isAtEnd: Bool { position == tokens.count }
        private var next: Token? { position < tokens.count ? tokens[position] : nil }

        private mutating func take(_ symbols: Character...) -> Character? {
            guard case .symbol(let symbol) = next, symbols.contains(symbol) else { return nil }
            position += 1
            return symbol
        }

        mutating func sum() -> Double? {
            guard var left = product() else { return nil }
            while let symbol = take("+", "-") {
                guard var right = product() else { return nil }
                // 500 + 10% means 10% of the 500.
                if isPercentage { right *= left }
                left = symbol == "+" ? left + right : left - right
                isPercentage = false
                didCalculate = true
            }
            return left
        }

        private mutating func product() -> Double? {
            guard var left = signed() else { return nil }
            while true {
                if let symbol = take("*", "/") {
                    guard let right = signed() else { return nil }
                    left = symbol == "*" ? left * right : left / right
                } else if next == .of {
                    position += 1
                    guard let right = signed() else { return nil }
                    left *= right
                } else {
                    return left
                }
                isPercentage = false
                didCalculate = true
            }
        }

        private mutating func signed() -> Double? {
            if take("-") != nil { return signed().map { -$0 } }
            if take("+") != nil { return signed() }
            return power()
        }

        private mutating func power() -> Double? {
            guard let base = value() else { return nil }
            guard take("^") != nil else { return base }
            // Right to left: 2^3^2 is 2^9.
            guard let exponent = signed() else { return nil }
            isPercentage = false
            didCalculate = true
            return pow(base, exponent)
        }

        private mutating func value() -> Double? {
            var result: Double
            isPercentage = false
            switch next {
            case .number(let number):
                position += 1
                result = number
            case .function(let name):
                position += 1
                guard let argument = value(), let function = Calculator.functions[name] else { return nil }
                result = function(argument)
                isPercentage = false
                didCalculate = true
            case .symbol("("):
                position += 1
                guard let inner = sum(), take(")") != nil else { return nil }
                result = inner
                isPercentage = false
            default:
                return nil
            }
            if take("%") != nil {
                result /= 100
                isPercentage = true
                didCalculate = true
            }
            return result
        }
    }
}
