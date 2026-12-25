import AppKit
import WindowKit

/// A display's frames, measured down from the top left of the main display.
@MainActor
struct ScreenArea: Equatable {
    let frame: CGRect
    /// Without the menu bar and Dock.
    let visible: CGRect

    /// Left to right.
    static var all: [ScreenArea] {
        NSScreen.screens.map { ScreenArea(frame: flip($0.frame), visible: flip($0.visibleFrame)) }
            .sorted { ($0.frame.minX, $0.frame.minY) < ($1.frame.minX, $1.frame.minY) }
    }

    /// Converts between AppKit's upward y axis and the window calls' downward one, in either direction.
    static func flip(_ rect: CGRect) -> CGRect {
        let height = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }
}

/// Moves windows and remembers where they were.
@MainActor
final class WindowSnapper {
    private struct Record {
        /// Where the user last put the window themselves.
        let original: CGRect
        let action: SnapAction
        /// Where the window ended up.
        let frame: CGRect
        /// Counts up, so later placements have higher numbers.
        let order: Int
    }

    private var records: [CGWindowID: Record] = [:]
    private var placements = 0

    /// When a window was tiled, if it's still where it was put.
    func tiledOrder(of id: CGWindowID, at frame: CGRect) -> Int? {
        guard let record = records[id], record.action.isTile, record.frame.isClose(to: frame) else { return nil }
        return record.order
    }

    func perform(_ action: SnapAction) {
        guard let window = WindowElement.focused(), !window.isFullScreen, let frame = window.frame else {
            NSSound.beep()
            return
        }
        if action == .restore {
            guard let record = records.removeValue(forKey: window.id) else { return NSSound.beep() }
            window.setFrame(record.original)
            return
        }
        let screens = ScreenArea.all
        guard let index = screens.indices.max(by: {
            screens[$0].frame.overlap(frame) < screens[$1].frame.overlap(frame)
        }) else { return }
        let last = records[window.id].flatMap { $0.frame.isClose(to: frame) ? $0.action : nil }
        let previous = screens[(index + screens.count - 1) % screens.count]
        let next = screens[(index + 1) % screens.count]

        switch action {
        case .previousDisplay, .nextDisplay:
            guard screens.count > 1 else { return NSSound.beep() }
            // A maximized window stays maximized.
            place(window, frame, last == .maximize ? .maximize : .center, on: action == .nextDisplay ? next : previous)
        // Pressed again, a half carries on to the near side of the next display.
        case .leftHalf where last == .leftHalf && screens.count > 1:
            place(window, frame, .rightHalf, on: previous)
        case .rightHalf where last == .rightHalf && screens.count > 1:
            place(window, frame, .leftHalf, on: next)
        default:
            place(window, frame, action, on: screens[index])
        }
    }

    func place(_ window: WindowElement, _ frame: CGRect, _ action: SnapAction, on screen: ScreenArea) {
        guard var target = action.frame(for: frame, in: screen.visible) else { return }
        if window.isResizable {
            window.setFrame(target)
        } else {
            target = frame.size.centered(in: target).kept(inside: screen.visible)
            window.setPosition(target.origin)
        }
        guard var result = window.frame else { return }
        // Some windows refuse to get that small. Keep them on the display.
        let kept = result.kept(inside: screen.visible)
        if !kept.isClose(to: result) {
            window.setPosition(kept.origin)
            result = window.frame ?? kept
        }
        let record = records[window.id]
        let original = record.flatMap { $0.frame.isClose(to: frame) ? $0.original : nil } ?? frame
        placements += 1
        records[window.id] = Record(original: original, action: action, frame: result, order: placements)
        forgetClosedWindows()
    }

    /// The size a snapped window had before, for when it's dragged away. Forgets the window.
    func takeOriginalSize(of id: CGWindowID, at frame: CGRect) -> CGSize? {
        guard let record = records[id], record.frame.isClose(to: frame) else { return nil }
        records[id] = nil
        return record.original.size
    }

    private func forgetClosedWindows() {
        guard records.count > 50 else { return }
        let list = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[CFString: Any]] ?? []
        let open = Set(list.compactMap { $0[kCGWindowNumber] as? CGWindowID })
        records = records.filter { open.contains($0.key) }
    }
}

extension CGRect {
    fileprivate func overlap(_ other: CGRect) -> CGFloat {
        let shared = intersection(other)
        return shared.isNull ? 0 : shared.width * shared.height
    }
}
