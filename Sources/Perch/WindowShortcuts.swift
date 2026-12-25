import AppKit
import Carbon.HIToolbox
import WindowKit

/// Window snapping's shortcuts and menu. Same keys as Rectangle's defaults.
@MainActor
final class WindowShortcuts {
    private struct Shortcut {
        let action: SnapAction
        let title: String
        let keyCode: Int
        /// How the menu shows the key.
        let label: String
        var extra: NSEvent.ModifierFlags = []
        var flags: NSEvent.ModifierFlags { [.control, .option, extra] }
    }

    private static func arrow(_ key: Int) -> String { String(UnicodeScalar(UInt32(key))!) }

    private static let groups: [[Shortcut]] = [
        [
            Shortcut(action: .leftHalf, title: "Left Half", keyCode: kVK_LeftArrow, label: arrow(NSLeftArrowFunctionKey)),
            Shortcut(action: .rightHalf, title: "Right Half", keyCode: kVK_RightArrow, label: arrow(NSRightArrowFunctionKey)),
            Shortcut(action: .topHalf, title: "Top Half", keyCode: kVK_UpArrow, label: arrow(NSUpArrowFunctionKey)),
            Shortcut(action: .bottomHalf, title: "Bottom Half", keyCode: kVK_DownArrow, label: arrow(NSDownArrowFunctionKey)),
        ],
        [
            Shortcut(action: .topLeft, title: "Top Left", keyCode: kVK_ANSI_U, label: "u"),
            Shortcut(action: .topRight, title: "Top Right", keyCode: kVK_ANSI_I, label: "i"),
            Shortcut(action: .bottomLeft, title: "Bottom Left", keyCode: kVK_ANSI_J, label: "j"),
            Shortcut(action: .bottomRight, title: "Bottom Right", keyCode: kVK_ANSI_K, label: "k"),
        ],
        [
            Shortcut(action: .firstThird, title: "First Third", keyCode: kVK_ANSI_D, label: "d"),
            Shortcut(action: .centerThird, title: "Center Third", keyCode: kVK_ANSI_F, label: "f"),
            Shortcut(action: .lastThird, title: "Last Third", keyCode: kVK_ANSI_G, label: "g"),
            Shortcut(action: .firstTwoThirds, title: "First Two Thirds", keyCode: kVK_ANSI_E, label: "e"),
            Shortcut(action: .centerTwoThirds, title: "Center Two Thirds", keyCode: kVK_ANSI_R, label: "r"),
            Shortcut(action: .lastTwoThirds, title: "Last Two Thirds", keyCode: kVK_ANSI_T, label: "t"),
        ],
        [
            Shortcut(action: .maximize, title: "Maximize", keyCode: kVK_Return, label: "\r"),
            Shortcut(action: .maximizeHeight, title: "Maximize Height", keyCode: kVK_UpArrow,
                     label: arrow(NSUpArrowFunctionKey), extra: .shift),
            Shortcut(action: .larger, title: "Make Larger", keyCode: kVK_ANSI_Equal, label: "="),
            Shortcut(action: .smaller, title: "Make Smaller", keyCode: kVK_ANSI_Minus, label: "-"),
            Shortcut(action: .center, title: "Center", keyCode: kVK_ANSI_C, label: "c"),
            Shortcut(action: .restore, title: "Restore", keyCode: kVK_Delete, label: "\u{8}"),
        ],
        [
            Shortcut(action: .previousDisplay, title: "Previous Display", keyCode: kVK_LeftArrow,
                     label: arrow(NSLeftArrowFunctionKey), extra: .command),
            Shortcut(action: .nextDisplay, title: "Next Display", keyCode: kVK_RightArrow,
                     label: arrow(NSRightArrowFunctionKey), extra: .command),
        ],
    ]

    private nonisolated static let rectangleID = "com.knollsoft.Rectangle"

    private let hotKeys: HotKeys
    private let requestPermission: () -> Void
    private let snapper = WindowSnapper()
    private lazy var groups = WindowGroups(snapper: snapper)
    private lazy var dragSnapper = DragSnapper(snapper: snapper) { [weak self] in self?.groups.checkSoon() }
    private var registered: [UInt32] = []

    init(hotKeys: HotKeys, requestPermission: @escaping () -> Void) {
        self.hotKeys = hotKeys
        self.requestPermission = requestPermission
    }

    private var rectangle: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.rectangleID).first { !$0.isTerminated }
    }

    func start() {
        // Rectangle uses the same keys, so only one of the two may be active.
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == Self.rectangleID else { return }
                MainActor.assumeIsolated { self?.update() }
            }
        }
        update()
    }

    private func update() {
        let isActive = rectangle == nil
        dragSnapper.isEnabled = isActive
        groups.isRunning = isActive
        if isActive, registered.isEmpty {
            registered = Self.groups.joined().compactMap { shortcut in
                hotKeys.add(shortcut.keyCode, modifiers: Self.carbon(shortcut.flags)) { [weak self] isPressed in
                    if isPressed { self?.perform(shortcut.action) }
                }
            }
        } else if !isActive {
            registered.forEach(hotKeys.remove)
            registered = []
        }
    }

    private func perform(_ action: SnapAction) {
        guard AXIsProcessTrusted() else { return requestPermission() }
        snapper.perform(action)
    }

    /// The same actions for the launcher.
    var commands: [LauncherItem] {
        Self.groups.joined().map { shortcut in
            LauncherItem(title: shortcut.title, subtitle: "Snap window", icon: .badge("macwindow", .systemPurple)) { [weak self] in
                self?.perform(shortcut.action)
            }
        }
    }

    /// Both use the same shortcuts, so Perch waits until Rectangle is closed.
    func quitRectangle() { rectangle?.terminate() }

    /// Nil while Rectangle does the snapping.
    func menu() -> NSMenu? {
        guard rectangle == nil else { return nil }
        let submenu = NSMenu()
        let together = ActionItem("Keep Snapped Windows Together") { [groups] in groups.isEnabled.toggle() }
        together.state = groups.isEnabled ? .on : .off
        together.toolTip = "Clicking one snapped window brings the ones beside it forward too."
        submenu.addItem(together)
        for group in Self.groups {
            if submenu.numberOfItems > 0 { submenu.addItem(.separator()) }
            for shortcut in group {
                let item = ActionItem(shortcut.title) { [weak self] in self?.perform(shortcut.action) }
                item.keyEquivalent = shortcut.label
                item.keyEquivalentModifierMask = shortcut.flags
                submenu.addItem(item)
            }
        }
        return submenu
    }

    private static func carbon(_ flags: NSEvent.ModifierFlags) -> Int {
        (flags.contains(.control) ? controlKey : 0) | (flags.contains(.option) ? optionKey : 0)
            | (flags.contains(.shift) ? shiftKey : 0) | (flags.contains(.command) ? cmdKey : 0)
    }
}
