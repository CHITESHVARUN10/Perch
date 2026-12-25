import AppKit

/// Small pill below the menu bar that shows a level while keys change it.
@MainActor
final class LevelPopup {
    private static let size = NSSize(width: 300, height: 64)

    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let percent = NSTextField(labelWithString: "")
    private let track = TrackView()
    /// Exists only while showing.
    private var panel: NSPanel?
    private var hide: Task<Void, Never>?

    func show(_ name: String, symbol: String, fraction: Double, on screen: NSScreen?, below anchor: NSRect?) {
        title.stringValue = name
        percent.stringValue = "\(Int((fraction * 100).rounded()))%"
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        track.fraction = fraction

        guard let screen = screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        // Open under Perch's icon when it's on this screen, otherwise in the corner.
        let center = anchor.flatMap { screen.frame.intersects($0) ? $0.midX : nil } ?? area.maxX
        let x = min(max(center - Self.size.width / 2, area.minX + 10), area.maxX - Self.size.width - 10)
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.setFrameOrigin(NSPoint(x: x, y: area.maxY - Self.size.height - 10))
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hide?.cancel()
        hide = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                panel.animator().alphaValue = 0
            }
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
            self.panel = nil
            Memory.giveBackSoon()
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.colorSpace = .sRGB  // each color format costs macOS 1.6 MB of tables
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        title.font = .systemFont(ofSize: 12, weight: .medium)
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        percent.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        percent.textColor = .secondaryLabelColor
        icon.symbolConfiguration = .init(pointSize: 20, weight: .medium)
        icon.contentTintColor = .labelColor

        let content = NSView()
        for view in [icon, title, percent, track] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: content.leadingAnchor, constant: 34),
            icon.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            title.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 60),
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: 13),
            percent.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -26),
            percent.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
            title.trailingAnchor.constraint(lessThanOrEqualTo: percent.leadingAnchor, constant: -8),
            track.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            track.trailingAnchor.constraint(equalTo: percent.trailingAnchor),
            track.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 4),
            track.heightAnchor.constraint(equalToConstant: 14),
        ])
        let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: Self.size))
        glass.cornerRadius = Self.size.height / 2
        glass.contentView = content
        panel.contentView = glass
        return panel
    }
}

private final class TrackView: NSView {
    var fraction = 0.0 { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let line = NSRect(x: 0, y: bounds.midY - 2, width: bounds.width, height: 4)
        NSColor.labelColor.withAlphaComponent(0.25).setFill()
        NSBezierPath(roundedRect: line, xRadius: 2, yRadius: 2).fill()

        let thumb = NSSize(width: 18, height: 14)
        let x = min(max(fraction, 0), 1) * (bounds.width - thumb.width)
        NSColor.labelColor.setFill()
        var filled = line
        filled.size.width = x + thumb.width / 2
        NSBezierPath(roundedRect: filled, xRadius: 2, yRadius: 2).fill()
        NSBezierPath(roundedRect: NSRect(origin: NSPoint(x: x, y: bounds.midY - thumb.height / 2), size: thumb),
                     xRadius: thumb.height / 2, yRadius: thumb.height / 2).fill()
    }
}
