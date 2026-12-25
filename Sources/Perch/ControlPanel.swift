import AppKit

/// The window under Perch's menu bar icon. It exists only while open.
@MainActor
final class ControlPanel: NSObject, NSWindowDelegate {
    private static let width: CGFloat = 348
    private static let margin: CGFloat = 12

    private var window: NSPanel?
    private var stack: NSStackView?
    private weak var button: NSStatusBarButton?
    private var lastClose = Date.distantPast
    var onClose: () -> Void = {}

    var isOpen: Bool { window != nil }
    /// A click on the icon closes the panel by itself, and shouldn't open it again.
    var justClosed: Bool { lastClose.timeIntervalSinceNow > -0.2 }

    func open(_ views: [NSView], below button: NSStatusBarButton) {
        self.button = button
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.stack = stack
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: Self.margin),
            stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            stack.widthAnchor.constraint(equalToConstant: Self.width - 2 * Self.margin),
        ])
        let glass = NSGlassEffectView()
        glass.cornerRadius = 26
        glass.contentView = content

        let window = PopoverPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 100),
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.level = .popUpMenu
        window.isOpaque = false
        window.backgroundColor = .clear
        window.colorSpace = .sRGB  // each color format costs macOS 1.6 MB of tables
        window.hasShadow = false  // the glass draws its own; the window's would be square
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        window.onEscape = { [weak self] in self?.close() }
        window.delegate = self
        window.contentView = glass
        self.window = window
        replace(views)
        window.makeKeyAndOrderFront(nil)
        // After the click ends, which would clear it.
        DispatchQueue.main.async { [weak self] in
            if self?.isOpen == true { button.highlight(true) }
        }
    }

    func replace(_ views: [NSView]) {
        guard let stack else { return }
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for view in views {
            stack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        fit()
    }

    /// Call after rows appear or disappear.
    func fit() {
        guard let window, let stack, let anchor = button?.window else { return }
        stack.layoutSubtreeIfNeeded()
        let height = stack.fittingSize.height + 2 * Self.margin
        let area = (anchor.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(anchor.frame.midX - Self.width / 2, area.minX + 8), area.maxX - Self.width - 8)
        window.setFrame(NSRect(x: x.rounded(), y: anchor.frame.minY - 6 - height, width: Self.width, height: height),
                        display: true)
    }

    func close() {
        guard let window else { return }
        self.window = nil
        stack = nil
        lastClose = Date()
        button?.highlight(false)
        window.delegate = nil
        window.orderOut(nil)
        onClose()
    }

    func windowDidResignKey(_ notification: Notification) { close() }
}

private final class PopoverPanel: NSPanel {
    var onEscape: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onEscape() }
}

/// A rounded group of rows.
final class Card: NSView {
    init(_ rows: [NSView]) {
        super.init(frame: .zero)
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
        ] + rows.map { $0.widthAnchor.constraint(equalTo: stack.widthAnchor) })
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.07).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 16, yRadius: 16).fill()
    }
}

/// A card's title, with an optional button at the end.
final class CardHeader: NSStackView {
    init(_ title: String, button: NSView? = nil) {
        super.init(frame: .zero)
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addView(label, in: .leading)
        if let button { addView(button, in: .trailing) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

/// A plain text button, such as "All Modes".
final class TextButton: NSButton {
    private let handler: @MainActor (NSView) -> Void

    init(_ title: String, symbol: String? = nil, opensMenu: Bool = false, handler: @escaping @MainActor (NSView) -> Void) {
        self.handler = handler
        super.init(frame: .zero)
        self.title = title
        font = .systemFont(ofSize: 12)
        isBordered = false
        contentTintColor = .secondaryLabelColor
        if let name = symbol ?? (opensMenu ? "chevron.down" : nil) {
            let size: CGFloat = symbol == nil ? 9 : 12
            image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: size, weight: .semibold))
            imagePosition = symbol == nil ? .imageTrailing : .imageLeading
            imageHugsTitle = true
        }
        lineBreakMode = .byTruncatingTail
        target = self
        action = #selector(run)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func run() { handler(self) }
}

/// A button with an icon, a title and a detail line. The icon lights up while it's on.
final class Tile: NSView {
    private let handler: @MainActor (NSView) -> Void
    private let title: String
    private let detailLabel = NSTextField(labelWithString: "")
    private let isOn: Bool
    private var isHovered = false { didSet { needsDisplay = true } }
    private var isPressed = false { didSet { needsDisplay = true } }

    init(_ title: String, detail: String, symbol: String, isOn: Bool = false, opensMenu: Bool = false,
         handler: @escaping @MainActor (NSView) -> Void) {
        self.handler = handler
        self.isOn = isOn
        self.title = title
        super.init(frame: .zero)
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: 13, weight: .medium)
        icon.contentTintColor = isOn ? .white : .labelColor
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        detailLabel.font = .systemFont(ofSize: 11)
        detailLabel.textColor = .secondaryLabelColor
        let chevron = NSImageView(image: NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil) ?? NSImage())
        chevron.symbolConfiguration = .init(pointSize: 9, weight: .semibold)
        chevron.contentTintColor = .secondaryLabelColor
        chevron.isHidden = !opensMenu
        for view in [icon, titleLabel, detailLabel, chevron] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        for label in [titleLabel, detailLabel] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 42).isActive = true
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: opensMenu ? -22 : -8).isActive = true
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 44),
            icon.centerXAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.bottomAnchor.constraint(equalTo: centerYAnchor, constant: 1),
            detailLabel.topAnchor.constraint(equalTo: centerYAnchor, constant: 1),
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -9),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        show(detail)
    }

    func show(_ detail: String) {
        detailLabel.stringValue = detail
        setAccessibilityLabel("\(title), \(detail)")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Two tiles side by side.
    static func pair(_ first: Tile, _ second: Tile) -> NSView {
        let row = NSStackView(views: [first, second])
        row.distribution = .fillEqually
        row.spacing = 8
        return row
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(isPressed ? 0.2 : isHovered ? 0.14 : 0.08).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        (isOn ? NSColor.controlAccentColor : NSColor.labelColor.withAlphaComponent(0.1)).setFill()
        NSBezierPath(ovalIn: NSRect(x: 8, y: bounds.midY - 14, width: 28, height: 28)).fill()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // The labels inside shouldn't take clicks.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseDown(with event: NSEvent) { isPressed = true }
    override func mouseUp(with event: NSEvent) {
        isPressed = false
        if bounds.contains(convert(event.locationInWindow, from: nil)) { handler(self) }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityPerformPress() -> Bool { handler(self); return true }
}
