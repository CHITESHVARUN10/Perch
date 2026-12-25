import CoreGraphics

extension SnapAction {
    /// True for positions that share a display with other windows.
    public var isTile: Bool {
        switch self {
        case .maximize, .maximizeHeight, .center, .larger, .smaller, .restore, .previousDisplay, .nextDisplay: false
        default: true
        }
    }
}

public enum WindowGroup {
    public struct Window: Equatable, Sendable {
        public let id: CGWindowID
        public let frame: CGRect
        /// When it was tiled, higher is later. Nil if it isn't tiled.
        public let tiled: Int?

        public init(id: CGWindowID, frame: CGRect, tiled: Int?) {
            self.id = id
            self.frame = frame
            self.tiled = tiled
        }
    }

    /// The tiled windows that sit beside `focused` and are at least partly covered by others.
    /// `windows` are one display's, front to back. The result is in the order to raise them.
    public static func coveredNeighbors(of focused: CGWindowID, in windows: [Window]) -> [CGWindowID] {
        guard let first = windows.first(where: { $0.id == focused }), first.tiled != nil else { return [] }
        var group = [first]
        // Where tiles overlap, the one placed last belongs to the current layout.
        for window in windows.filter({ $0.tiled != nil && $0.id != focused }).sorted(by: { $0.tiled! > $1.tiled! })
        where group.allSatisfy({ !overlaps($0.frame, window.frame) }) { group.append(window) }

        let members = Set(group.map(\.id))
        let covered = group.dropFirst().filter { member in
            windows.prefix { $0.id != member.id }.contains { !members.contains($0.id) && overlaps($0.frame, member.frame) }
        }
        return covered.map(\.id).reversed()
    }

    /// Ignores slivers, since some windows can't take the exact size.
    private static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        let shared = a.intersection(b)
        return !shared.isNull && shared.width > 12 && shared.height > 12
    }
}
