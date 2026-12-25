import CoreGraphics

// All rectangles here have their origin at the top left of the main display, with y pointing down,
// which is how macOS's window calls report them.

public enum SnapAction: String, CaseIterable, Sendable {
    case leftHalf, rightHalf, topHalf, bottomHalf
    case topLeft, topRight, bottomLeft, bottomRight
    case firstThird, centerThird, lastThird
    case firstTwoThirds, centerTwoThirds, lastTwoThirds
    case maximize, maximizeHeight, center, larger, smaller, restore
    case previousDisplay, nextDisplay

    /// Where the window goes within `area`, the part of a display free of the menu bar and Dock.
    /// Nil for actions that need more than one display or the window's history.
    public func frame(for window: CGRect, in area: CGRect) -> CGRect? {
        switch self {
        case .leftHalf: area.part(x: 0...0.5)
        case .rightHalf: area.part(x: 0.5...1)
        case .topHalf: area.part(y: 0...0.5)
        case .bottomHalf: area.part(y: 0.5...1)
        case .topLeft: area.part(x: 0...0.5, y: 0...0.5)
        case .topRight: area.part(x: 0.5...1, y: 0...0.5)
        case .bottomLeft: area.part(x: 0...0.5, y: 0.5...1)
        case .bottomRight: area.part(x: 0.5...1, y: 0.5...1)
        case .firstThird: area.partAlongLongSide(0...1 / 3)
        case .centerThird: area.partAlongLongSide(1 / 3...2 / 3)
        case .lastThird: area.partAlongLongSide(2 / 3...1)
        case .firstTwoThirds: area.partAlongLongSide(0...2 / 3)
        case .centerTwoThirds: area.partAlongLongSide(1 / 6...5 / 6)
        case .lastTwoThirds: area.partAlongLongSide(1 / 3...1)
        case .maximize: area
        case .maximizeHeight: CGRect(x: window.minX, y: area.minY, width: window.width, height: area.height)
        case .center: window.size.centered(in: area)
        case .larger: window.resized(by: 30, in: area)
        case .smaller: window.resized(by: -30, in: area)
        case .restore, .previousDisplay, .nextDisplay: nil
        }
    }
}

extension CGSize {
    /// Centered in `area`, shrunk if it doesn't fit.
    public func centered(in area: CGRect) -> CGRect {
        let size = CGSize(width: min(width, area.width), height: min(height, area.height))
        return CGRect(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(),
                      width: size.width, height: size.height)
    }
}

extension CGRect {
    public func isClose(to other: CGRect, within tolerance: CGFloat = 2) -> Bool {
        abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }

    /// Moved the least distance needed to be inside `area`. The top left wins if it doesn't fit.
    public func kept(inside area: CGRect) -> CGRect {
        CGRect(x: max(min(minX, area.maxX - width), area.minX), y: max(min(minY, area.maxY - height), area.minY),
               width: width, height: height)
    }

    /// Edges are rounded rather than sizes, so neighbours meet without a gap.
    fileprivate func part(x: ClosedRange<CGFloat> = 0...1, y: ClosedRange<CGFloat> = 0...1) -> CGRect {
        let left = (minX + width * x.lowerBound).rounded(), right = (minX + width * x.upperBound).rounded()
        let top = (minY + height * y.lowerBound).rounded(), bottom = (minY + height * y.upperBound).rounded()
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// Side by side on a wide display, stacked on a tall one.
    fileprivate func partAlongLongSide(_ range: ClosedRange<CGFloat>) -> CGRect {
        width >= height ? part(x: range) : part(y: range)
    }

    /// Grows or shrinks around the middle, but keeps edges that touch the side of the display there.
    fileprivate func resized(by change: CGFloat, in area: CGRect) -> CGRect {
        let fillsArea = isClose(to: area, within: 5)
        func resize(_ low: CGFloat, _ high: CGFloat, _ areaLow: CGFloat, _ areaHigh: CGFloat) -> (CGFloat, CGFloat) {
            let atLow = abs(low - areaLow) <= 5, atHigh = abs(high - areaHigh) <= 5
            // Full height or width stays that way, unless the whole window is maximized.
            if atLow && atHigh && !(fillsArea && change < 0) { return (areaLow, areaHigh) }
            let size = min(high - low + change, areaHigh - areaLow)
            if fillsArea { return (low - change / 2, low - change / 2 + size) }
            if atLow { return (areaLow, areaLow + size) }
            if atHigh { return (areaHigh - size, areaHigh) }
            let start = max(min(low - change / 2, areaHigh - size), areaLow)
            return (start, start + size)
        }
        let (left, right) = resize(minX, maxX, area.minX, area.maxX)
        let (top, bottom) = resize(minY, maxY, area.minY, area.maxY)
        let result = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        let isTooSmall = result.width < area.width / 4 || result.height < area.height / 4
        return change < 0 && isTooSmall ? self : result
    }
}
