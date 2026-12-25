import AppKit
import CPrivate

/// Another app's window, controlled through Accessibility.
@MainActor
struct WindowElement {
    let id: CGWindowID
    private let element: AXUIElement
    private let app: AXUIElement

    private init?(_ element: AXUIElement, app: AXUIElement) {
        var id: CGWindowID = 0
        guard _AXUIElementGetWindow(element, &id) == .success, id != 0 else { return nil }
        self.id = id
        self.element = element
        self.app = app
    }

    static func focused() -> WindowElement? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let app = application(pid)
        guard let value = read(app, kAXFocusedWindowAttribute), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return WindowElement(value as! AXUIElement, app: app)
    }

    static func find(_ id: CGWindowID, pid: pid_t) -> WindowElement? {
        let app = application(pid)
        let windows = read(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        return windows.lazy.compactMap { WindowElement($0, app: app) }.first { $0.id == id }
    }

    var isFullScreen: Bool { Self.read(element, "AXFullScreen") as? Bool ?? false }

    var isResizable: Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &settable) == .success
            && settable.boolValue
    }

    var frame: CGRect? {
        guard let position = Self.read(element, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = Self.read(element, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &frame.size) else { return nil }
        return frame
    }

    func setFrame(_ frame: CGRect) {
        // Some apps animate, and so ignore, changes while this assistive mode is on.
        let enhanced = "AXEnhancedUserInterface"
        let wasEnhanced = Self.read(app, enhanced) as? Bool == true
        if wasEnhanced { AXUIElementSetAttributeValue(app, enhanced as CFString, kCFBooleanFalse) }
        // Size, then position, then size again: macOS trims a window that would
        // stick out of its current display, so the first size may not hold.
        setSize(frame.size)
        setPosition(frame.origin)
        setSize(frame.size)
        if wasEnhanced { AXUIElementSetAttributeValue(app, enhanced as CFString, kCFBooleanTrue) }
    }

    /// Puts the window in front of everything and gives it the keyboard.
    func bringToFront(pid: pid_t) {
        _ = PrivateWindowBringToFront(pid, id)
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }

    func setPosition(_ position: CGPoint) {
        var position = position
        if let value = AXValueCreate(.cgPoint, &position) {
            AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
        }
    }

    func setSize(_ size: CGSize) {
        var size = size
        if let value = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
        }
    }

    private static func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)  // don't hang on an app that's frozen
        return app
    }

    private static func read(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }
}
