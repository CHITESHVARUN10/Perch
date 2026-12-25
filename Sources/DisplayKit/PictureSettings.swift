/// What a monitor says it accepts for settings that are lists.
public struct MonitorChoices: Equatable, Sendable {
    public let colorPresets: [Int]
    public let pictureModes: [Int]

    /// `description` looks like `(…vcp(10 12 14(05 08 0B) 16 DC(00 03))…)`.
    init(_ description: String) {
        colorPresets = Self.values(of: "14", in: description)
        pictureModes = Self.values(of: "DC", in: description)
    }

    private static func values(of code: String, in description: String) -> [Int] {
        guard let settings = description.range(of: "vcp("),
              let start = description[settings.upperBound...].firstRange(of: " \(code)(") else { return [] }
        return description[start.upperBound...].prefix { $0 != ")" }.split(separator: " ").compactMap { Int($0, radix: 16) }
    }
}

/// A look the monitor offers in its own menu.
public struct PictureMode: Equatable, Sendable {
    public let name: String
    public let value: Int

    /// Only modes whose names are known. The numbers mean different things on different brands.
    public static func available(_ values: [Int], vendor: UInt32) -> [PictureMode] {
        if vendor == 0x09D1 {
            return values.flatMap { value -> [PictureMode] in
                switch value {
                case 0x00: [PictureMode(name: "Standard", value: value)]
                case 0x0F: [PictureMode(name: "M-book", value: value)]
                case 0x12: [PictureMode(name: "User", value: value)]
                // One number in the monitor's list stands for three eye-care modes.
                case 0x27: [PictureMode(name: "Care Mode", value: 0x0127), PictureMode(name: "Coding", value: 0x0227),
                            PictureMode(name: "ePaper", value: 0x0427)]
                case 0x28: [PictureMode(name: "Game", value: value)]
                case 0x32: [PictureMode(name: "Cinema", value: value)]
                default: []
                }
            }
        }
        let names = [0: "Standard", 1: "Productivity", 2: "Mixed", 3: "Movie", 4: "User", 5: "Game", 6: "Sports",
                     7: "Professional", 9: "Low Power"]
        return values.compactMap { value in names[value].map { PictureMode(name: $0, value: value) } }
    }
}

/// How warm or cool white looks, made by turning down some of the monitor's colors.
public enum Warmth {
    /// Values of the monitor's color preset.
    public static let neutralPreset = 0x05, customPreset = 0x0B

    /// Parts of full red, green and blue for -1 (coolest) to 1 (warmest).
    public static func colors(for warmth: Double) -> (red: Double, green: Double, blue: Double) {
        let amount = min(abs(warmth), 1)
        return warmth > 0 ? (1, 1 - 0.2 * amount, 1 - 0.5 * amount) : (1 - 0.3 * amount, 1 - 0.12 * amount, 1)
    }

    /// The opposite of `colors`.
    public static func value(red: Double, blue: Double) -> Double {
        let strongest = max(red, blue)
        guard strongest > 0 else { return 0 }
        return blue < red ? min((1 - blue / strongest) / 0.5, 1) : -min((1 - red / strongest) / 0.3, 1)
    }

    /// Roughly where the monitor's own presets sit. Nil when the picture mode decides the color itself.
    public static func value(preset: Int) -> Double? {
        switch preset {
        case 0x03: 0.75  // 4000 K
        case 0x04: 0.5   // 5000 K
        case 0x05, 0x06: 0
        case 0x07: -0.3  // 8200 K
        case 0x08: -0.5  // 9300 K
        case 0x09, 0x0A: -0.75
        default: nil
        }
    }
}
