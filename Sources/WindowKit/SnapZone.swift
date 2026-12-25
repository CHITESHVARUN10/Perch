import CoreGraphics

public enum SnapZone {
    private static let edge: CGFloat = 5
    private static let corner: CGFloat = 25
    private static let sideEnd: CGFloat = 150

    /// What happens if a window is dropped with the pointer at `point`, given the display's full frame.
    /// `previous` lets a drag across the bottom edge widen a third to two thirds.
    public static func action(at point: CGPoint, in frame: CGRect, previous: SnapAction? = nil) -> SnapAction? {
        guard point.x >= frame.minX, point.x <= frame.maxX, point.y >= frame.minY, point.y <= frame.maxY else {
            return nil
        }
        let left = point.x - frame.minX, right = frame.maxX - point.x
        let top = point.y - frame.minY, bottom = frame.maxY - point.y

        if top <= corner {
            if left < corner { return .topLeft }
            if right < corner { return .topRight }
        }
        if bottom <= corner {
            if left < corner { return .bottomLeft }
            if right < corner { return .bottomRight }
        }
        let isWide = frame.width >= frame.height
        if left < edge || right < edge {
            if top <= sideEnd { return .topHalf }
            if bottom <= sideEnd { return .bottomHalf }
            guard isWide else { return third(at: top / frame.height, previous: previous) }
            return left < edge ? .leftHalf : .rightHalf
        }
        if top < edge { return .maximize }
        if bottom < edge {
            return isWide ? third(at: left / frame.width, previous: previous) : (left < right ? .leftHalf : .rightHalf)
        }
        return nil
    }

    private static func third(at position: CGFloat, previous: SnapAction?) -> SnapAction {
        if position <= 1 / 3 { return .firstThird }
        if position >= 2 / 3 { return .lastThird }
        switch previous {
        case .firstThird, .firstTwoThirds: return .firstTwoThirds
        case .lastThird, .lastTwoThirds: return .lastTwoThirds
        default: return .centerThird
        }
    }
}
