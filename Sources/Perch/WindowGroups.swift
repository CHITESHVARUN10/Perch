import AppKit
import WindowKit

/// Keeps snapped windows visible together: when one comes to the front, so do the ones beside it.
@MainActor
final class WindowGroups {
    private struct OpenWindow {
        let id: CGWindowID
        let pid: pid_t
        let frame: CGRect
    }

    private let snapper: WindowSnapper
    private var observer: NSObjectProtocol?
    private var check: Task<Void, Never>?
    /// Raising windows switches apps, which mustn't start another round.
    private var ignoreUntil = Date.distantPast

    init(snapper: WindowSnapper) { self.snapper = snapper }

    var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "keepWindowsTogether") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "keepWindowsTogether") }
    }

    var isRunning = false {
        didSet {
            guard isRunning != oldValue else { return }
            let center = NSWorkspace.shared.notificationCenter
            if isRunning {
                observer = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                              object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.checkSoon() }
                }
            } else {
                observer.map(center.removeObserver)
                observer = nil
            }
        }
    }

    /// Waits a moment for the click or app switch to finish.
    func checkSoon() {
        guard isRunning, isEnabled, ignoreUntil < Date() else { return }
        check?.cancel()
        check = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            if !Task.isCancelled { self?.raiseNeighbors() }
        }
    }

    private func raiseNeighbors() {
        // Don't move windows in the middle of a drag.
        guard AXIsProcessTrusted(), NSEvent.pressedMouseButtons == 0,
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        let open = Self.openWindows()
        // Cheap test first: most of the time no snapped window is involved.
        guard open.contains(where: { $0.pid == pid && snapper.tiledOrder(of: $0.id, at: $0.frame) != nil }),
              let focused = WindowElement.focused(), let frame = open.first(where: { $0.id == focused.id })?.frame,
              let screen = ScreenArea.all.first(where: { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) })
        else { return }

        let windows = open.filter { $0.frame.intersects(screen.frame) }.map {
            WindowGroup.Window(id: $0.id, frame: $0.frame, tiled: snapper.tiledOrder(of: $0.id, at: $0.frame))
        }
        let covered = WindowGroup.coveredNeighbors(of: focused.id, in: windows)
        guard !covered.isEmpty else { return }
        ignoreUntil = Date(timeIntervalSinceNow: 0.6)
        for id in covered {
            guard let pid = open.first(where: { $0.id == id })?.pid else { continue }
            WindowElement.find(id, pid: pid)?.bringToFront(pid: pid)
        }
        // The window the user chose goes last, so it keeps the keyboard.
        focused.bringToFront(pid: pid)
    }

    /// Ordinary windows on screen, front to back.
    private static func openWindows() -> [OpenWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return (list as? [[CFString: Any]] ?? []).compactMap { info in
            guard info[kCGWindowLayer] as? Int == 0, info[kCGWindowAlpha] as? Double != 0,
                  let id = info[kCGWindowNumber] as? CGWindowID, let pid = info[kCGWindowOwnerPID] as? pid_t,
                  let bounds = info[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return OpenWindow(id: id, pid: pid, frame: frame)
        }
    }
}
