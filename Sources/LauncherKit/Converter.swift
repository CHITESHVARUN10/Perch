import Foundation

/// Converts units and currencies written as `5 miles to km`, `100 usd in inr`, `$20` or `72 f to c`.
public enum Converter {
    public struct Result: Equatable, Sendable {
        public let amount: Double
        public let from: String
        public let to: String
        /// Nil while exchange rates aren't available.
        public let value: Double?
        public let isCurrency: Bool
    }

    /// `rates` are units of each currency per US dollar. `home` is what a bare amount such as "$20" becomes.
    public static func convert(_ text: String, rates: [String: Double]?, home: String) -> Result? {
        guard text.count <= 100 else { return nil }
        let text = text.lowercased().trimmingCharacters(in: .whitespaces)
        // Try the last separator first, so "5 in to cm" splits at "to".
        for match in text.matches(of: /\s(?:to|in|into|as)(?=\s)|\s*(?:->|→|=)\s*/).reversed() {
            guard let (amount, from) = quantity(text[..<match.range.lowerBound], rates),
                  case let to = units(named: text[match.range.upperBound...], rates), !to.isEmpty else { continue }
            for source in from {
                for target in to {
                    if let result = convert(amount, source, target, rates) { return result }
                }
            }
        }
        guard let (amount, from) = quantity(Substring(text), rates) else { return nil }
        for case .currency(let code) in from {
            return convert(amount, .currency(code), .currency(code == home ? "USD" : home), rates)
        }
        return nil
    }

    public static func format(_ value: Double, isCurrency: Bool, grouped: Bool) -> String {
        guard isCurrency else { return Calculator.format(Double(String(format: "%.7g", value)) ?? value, grouped: grouped) }
        let decimals = abs(value) >= 1 || value == 0 ? 2 : 4
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = decimals
        formatter.maximumFractionDigits = decimals
        formatter.usesGroupingSeparator = grouped
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    private enum Unit {
        case currency(String)
        /// `base = amount * factor + offset`
        case measure(name: String, kind: String, factor: Double, offset: Double)
    }

    private static func convert(_ amount: Double, _ from: Unit, _ to: Unit, _ rates: [String: Double]?) -> Result? {
        switch (from, to) {
        case (.currency(let from), .currency(let to)):
            guard from != to else { return nil }
            var value: Double?
            if let source = rates?[from], let target = rates?[to], source > 0 { value = amount / source * target }
            return Result(amount: amount, from: from, to: to, value: value, isCurrency: true)
        case let (.measure(from, kind, factor, offset), .measure(to, otherKind, otherFactor, otherOffset)):
            guard kind == otherKind, from != to else { return nil }
            return Result(amount: amount, from: from, to: to,
                          value: (amount * factor + offset - otherOffset) / otherFactor, isCurrency: false)
        default: return nil
        }
    }

    /// Reads "100 usd", "$100" or "2 * 50 usd".
    private static func quantity(_ text: Substring, _ rates: [String: Double]?) -> (Double, [Unit])? {
        var text = text.trimmingCharacters(in: .whitespaces)
        if let first = text.first, symbols[first] != nil { text = text.dropFirst() + " " + String(first) }
        let number = text.prefix { "0123456789.,+-*/() ".contains($0) }
        let name = text[number.endIndex...]
        let plain = number.replacing(",", with: "").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, let amount = Double(plain) ?? Calculator.evaluate(plain) else { return nil }
        let units = units(named: name, rates)
        return units.isEmpty ? nil : (amount, units)
    }

    private static let symbols: [Character: String] = ["$": "USD", "€": "EUR", "£": "GBP", "₹": "INR", "¥": "JPY", "₩": "KRW"]
    private static let currencyNames = [
        "dollar": "USD", "dollars": "USD", "bucks": "USD", "euro": "EUR", "euros": "EUR", "pound": "GBP", "pounds": "GBP",
        "rupee": "INR", "rupees": "INR", "rs": "INR", "yen": "JPY", "yuan": "CNY", "dirham": "AED", "dirhams": "AED",
        "won": "KRW", "franc": "CHF", "francs": "CHF", "ringgit": "MYR", "baht": "THB", "riyal": "SAR", "riyals": "SAR",
    ]
    private static let knownCurrencies = Set(Locale.commonISOCurrencyCodes)

    /// Several when a word is ambiguous: pounds are money or weight.
    private static func units(named name: some StringProtocol, _ rates: [String: Double]?) -> [Unit] {
        let name = name.trimmingCharacters(in: .whitespaces)
        var found: [Unit] = []
        if let measure = measures[name] ?? (name.count > 3 && name.hasSuffix("s") ? measures[String(name.dropLast())] : nil) {
            found.append(measure)
        }
        let code = name.uppercased()
        if let currency = currencyNames[name] ?? (name.count == 1 ? symbols[name.first!] : nil) {
            found.append(.currency(currency))
        } else if code.count == 3, rates?[code] != nil || rates == nil && knownCurrencies.contains(code) {
            found.append(.currency(code))
        }
        return found
    }

    private static let measures: [String: Unit] = {
        var table: [String: Unit] = [:]
        func add(_ kind: String, _ units: [(names: String, factor: Double)]) {
            for unit in units {
                let names = unit.names.split(separator: "|").map(String.init)
                for name in names {
                    table[name.lowercased()] = .measure(name: names[0], kind: kind, factor: unit.factor, offset: 0)
                }
            }
        }
        add("length", [("m|meter|metre", 1), ("km|kilometer|kilometre|kms", 1000), ("cm|centimeter|centimetre", 0.01),
                       ("mm|millimeter|millimetre", 0.001), ("mi|mile", 1609.344), ("yd|yard", 0.9144),
                       ("ft|foot|feet", 0.3048), ("in|inch|inches|\"", 0.0254), ("nmi|nautical mile", 1852)])
        add("mass", [("kg|kilogram|kilo|kgs", 1), ("g|gram|gm|gms", 0.001), ("mg|milligram", 1e-6), ("t|tonne|ton", 1000),
                     ("lb|lbs|pound|pounds", 0.45359237), ("oz|ounce", 0.028349523125), ("st|stone", 6.35029318)])
        add("volume", [("L|liter|litre", 1), ("mL|milliliter|millilitre", 0.001), ("gal|gallon", 3.785411784),
                       ("qt|quart", 0.946352946), ("pt|pint", 0.473176473), ("cup", 0.2365882365),
                       ("fl oz|floz|fluid ounce", 0.0295735295625), ("tbsp|tablespoon", 0.01478676478125),
                       ("tsp|teaspoon", 0.00492892159375)])
        add("speed", [("km/h|kmh|kph|kmph", 1), ("mph|mi/h", 1.609344), ("m/s|mps", 3.6), ("kn|knot|kt", 1.852)])
        add("data", [("B|byte", 1), ("bit", 0.125), ("KB|kilobyte", 1e3), ("MB|megabyte", 1e6), ("GB|gigabyte", 1e9),
                     ("TB|terabyte", 1e12), ("KiB", 1024), ("MiB", 1_048_576), ("GiB", 1_073_741_824),
                     ("TiB", 1_099_511_627_776)])
        add("time", [("s|sec|second|secs", 1), ("ms|millisecond", 0.001), ("min|minute|mins", 60), ("h|hr|hour|hrs", 3600),
                     ("day|d", 86400), ("week|wk", 604_800), ("year|yr", 31_557_600)])
        add("area", [("m²|m2|sqm|sq m|square meter|square metre", 1), ("km²|km2|sq km|square kilometer", 1e6),
                     ("ft²|ft2|sqft|sq ft|square foot|square feet", 0.09290304), ("mi²|sq mi|square mile", 2_589_988.110336),
                     ("acre", 4046.8564224), ("ha|hectare", 10_000)])
        add("energy", [("kJ|kilojoule", 1), ("J|joule", 0.001), ("kcal|calorie|cal", 4.184), ("kWh", 3600)])
        for name in ["c", "°c", "celsius"] { table[name] = .measure(name: "°C", kind: "temperature", factor: 1, offset: 273.15) }
        for name in ["f", "°f", "fahrenheit"] {
            table[name] = .measure(name: "°F", kind: "temperature", factor: 5 / 9, offset: 273.15 - 32 * 5 / 9)
        }
        for name in ["k", "kelvin"] { table[name] = .measure(name: "K", kind: "temperature", factor: 1, offset: 0) }
        return table
    }()
}
