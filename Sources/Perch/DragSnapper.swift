import AppKit
import WindowKit

/// Snaps a window that's dragged to an edge of a display, with a preview of where it will land.
@MainActor
final class DragSnapper {
    private struct Drag {
        let id: CGWindowID
        let pid: pid_t
        let start: CGRect
        var window: WindowElement?
        var firstMove: TimeInterval?
        var lastCheck: TimeInterval = 0
        var target: (action: SnapAction, screen: ScreenArea)?
    }

    private let snapper: WindowSnapper
    /// Runs after an ordinary click, which may have switched windows.
    private let onClick: () -> Void
    private var monitor: Any?
    /// Only while a window may be moving, since dragging sends a hundred events a second.
    private var dragMonitor: Any?
    private var drag: Drag?
    private var preview: NSPanel?

    init(snapper: WindowSnapper, onClick: @escaping () -> Void) {
        self.snapper = snapper
        self.onClick = onClick
    }

    var isEnabled: Bool {
        get { monitor != nil }
        set {
            if newValue, monitor == nil {
                monitor = NSEvent.addGlobalMonitorForEvents(
                    matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
                    let isDown = event.type == .leftMouseDown
                    MainActor.assumeIsolated { isDown ? self?.begin() : self?.drop() }
                }
            } else if !newValue, let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
                end()
            }
        }
    }

    private func drop() {
        if drag?.window != nil { updateTarget() }
        if let drag, let window = drag.window, let target = drag.target, let frame = window.frame {
            snapper.place(window, frame, target.action, on: target.screen)
        }
        end()
        onClick()
    }

    private func begin() {
        end()
        let id = CGWindowID(NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0))
        guard AXIsProcessTrusted(), id != 0, let info = Self.info(id), info.layer == 0, info.pid != getpid() else { return }
        drag = Drag(id: id, pid: info.pid, start: info.frame)
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] event in
            let time = event.timestamp
            MainActor.assumeIsolated { self?.moved(at: time) }
        }
    }

    private func moved(at time: TimeInterval) {
        guard var current = drag else { return }
        if current.window == nil {
            // Most drags select text or move content. Check now and then whether the window itself moves,
            // and stop looking if it hasn't after a while.
            guard time - current.lastCheck > 0.05 else { return }
            if time - (current.firstMove ?? time) > 2 { return end() }
            current.firstMove = current.firstMove ?? time
            current.lastCheck = time
            drag = current
            guard let frame = Self.info(current.id)?.frame else { return end() }
            if frame.size != current.start.size { return end() }  // resizing, not moving
            guard frame.origin != current.start.origin,
                  let window = WindowElement.find(current.id, pid: current.pid), !window.isFullScreen else { return }
            current.window = window
            drag = current
            unsnap(window, from: current.start)
        }
        updateTarget()
    }

    /// Gives a snapped window its old size back as it's pulled away.
    private func unsnap(_ window: WindowElement, from start: CGRect) {
        guard let size = snapper.takeOriginalSize(of: window.id, at: start), let frame = window.frame else { return }
        window.setSize(size)
        // Keep the title bar under the pointer.
        let reach = frame.minX + size.width - min(32, size.width / 2)
        let pointer = pointerLocation()
        if pointer.x > reach { window.setPosition(CGPoint(x: frame.minX + pointer.x - reach, y: frame.minY)) }
    }

    private func updateTarget() {
        let point = pointerLocation()
        let old = drag?.target
        let new = ScreenArea.all.lazy.compactMap { screen in
            SnapZone.action(at: point, in: screen.frame, previous: old?.screen == screen ? old?.action : nil)
                .map { (action: $0, screen: screen) }
        }.first
        guard new?.action != old?.action || new?.screen != old?.screen else { return }
        drag?.target = new
        if let new, let frame = new.action.frame(for: .zero, in: new.screen.visible) {
            showPreview(ScreenArea.flip(frame))
        } else {
            preview?.orderOut(nil)
        }
    }

    private func end() {
        drag = nil
        preview?.orderOut(nil)
        preview = nil
        dragMonitor.map(NSEvent.removeMonitor)
        dragMonitor = nil
    }

    private func pointerLocation() -> CGPoint {
        ScreenArea.flip(CGRect(origin: NSEvent.mouseLocation, size: .zero)).origin
    }

    private func showPreview(_ frame: CGRect) {
        let panel = preview ?? makePreview()
        preview = panel
        panel.setFrame(frame.insetBy(dx: 6, dy: 6), display: true)
        panel.orderFrontRegardless()
    }

    private func makePreview() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.colorSpace = .sRGB  // each color format costs macOS 1.6 MB of tables
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 14
        box.borderWidth = 2
        box.borderColor = .controlAccentColor.withAlphaComponent(0.8)
        box.fillColor = .controlAccentColor.withAlphaComponent(0.2)
        panel.contentView = box
        return panel
    }

    private static func info(_ id: CGWindowID) -> (frame: CGRect, pid: pid_t, layer: Int)? {
        guard let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[CFString: Any]])?.first,
              let bounds = info[kCGWindowBounds] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds),
              let pid = info[kCGWindowOwnerPID] as? pid_t,
              let layer = info[kCGWindowLayer] as? Int else { return nil }
        return (frame, pid, layer)
    }
}
