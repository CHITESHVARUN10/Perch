import CoreGraphics

/// One selectable mode, as plain values so it can be sorted and tested without a display.
public struct DisplayMode: Hashable, Codable, Sendable {
    public let id: Int32
    /// Size the desktop "looks like", in points.
    public let width: Int
    public let height: Int
    /// Size macOS actually renders, in pixels.
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let refreshRate: Double
    /// False for modes macOS lists but doesn't recommend for a desktop.
    public let isDesktopUsable: Bool

    public init(id: Int32, width: Int, height: Int, pixelWidth: Int, pixelHeight: Int,
                refreshRate: Double, isDesktopUsable: Bool) {
        self.id = id
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.refreshRate = refreshRate
        self.isDesktopUsable = isDesktopUsable
    }

    init(_ mode: CGDisplayMode) {
        self.init(id: mode.ioDisplayModeID, width: mode.width, height: mode.height,
                  pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight,
                  refreshRate: mode.refreshRate, isDesktopUsable: mode.isUsableForDesktopGUI())
    }

    public var isHiDPI: Bool { pixelWidth > width }
    public var hertz: Int { Int(refreshRate.rounded()) }
    public var sizeLabel: String { "\(width) × \(height)" }

    /// Same picture to the user. Ignores `id`, which macOS can reassign.
    public func looksSame(as other: DisplayMode) -> Bool {
        hasSameSize(as: other) && hertz == other.hertz
    }

    /// Same desktop size and sharpness; only the refresh rate may differ.
    public func hasSameSize(as other: DisplayMode) -> Bool {
        width == other.width && height == other.height && isHiDPI == other.isHiDPI
    }
}

/// What makes two modes look identical to the user.
private struct ModeKey: Hashable {
    let w, h, pw, hz: Int
}

extension [DisplayMode] {
    /// Desktop-usable modes with duplicates removed: largest first, then fastest first.
    public var selectable: [DisplayMode] {
        var seen = Set<ModeKey>()
        return filter(\.isDesktopUsable)
            .sorted { ($0.width, $0.height, $0.refreshRate) > ($1.width, $1.height, $1.refreshRate) }
            .filter { seen.insert(ModeKey(w: $0.width, h: $0.height, pw: $0.pixelWidth, hz: $0.hertz)).inserted }
    }

    /// One mode per size, keeping the refresh rate closest to `hertz`.
    public func sizes(hiDPI: Bool, preferring hertz: Int) -> [DisplayMode] {
        var result: [DisplayMode] = []
        for mode in selectable where mode.isHiDPI == hiDPI {
            if let i = result.firstIndex(where: { $0.hasSameSize(as: mode) }) {
                if abs(mode.hertz - hertz) < abs(result[i].hertz - hertz) { result[i] = mode }
            } else {
                result.append(mode)
            }
        }
        return result
    }

    public func refreshRates(for mode: DisplayMode) -> [DisplayMode] {
        selectable.filter { $0.hasSameSize(as: mode) }
    }

    /// The same desktop size with HiDPI on or off, or nil if the display doesn't offer it.
    public func counterpart(of mode: DisplayMode, hiDPI: Bool) -> DisplayMode? {
        sizes(hiDPI: hiDPI, preferring: mode.hertz)
            .first { $0.width == mode.width && $0.height == mode.height }
    }

    /// Slider stops, smallest first: sizes with the panel's own shape, as sharp as `mode`.
    public func sliderStops(for mode: DisplayMode) -> [DisplayMode] {
        guard let largest = selectable.first else { return [] }
        let shape = Double(largest.width) / Double(largest.height)
        return sizes(hiDPI: mode.isHiDPI, preferring: mode.hertz)
            .filter { stop in
                stop.hasSameSize(as: mode)
                    || (stop.width >= 1024 && abs(Double(stop.width) / Double(stop.height) - shape) < 0.02)
            }
            .reversed()
    }
}
