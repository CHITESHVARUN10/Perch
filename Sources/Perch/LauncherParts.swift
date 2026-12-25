import AppKit

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// What Return does, and ⌘K when there's more.
final class KeyHints: NSStackView {
    init() {
        super.init(frame: .zero)
        spacing = 6
        setHuggingPriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ item: LauncherItem?) {
        arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let actions = item?.actions, let first = actions.first else { return }
        add(first.title, key: "↩")
        if actions.count > 1 { add("More", key: "⌘K") }
    }

    private func add(_ name: String, key: String) {
        let label = NSTextField(labelWithString: name)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        if let last = arrangedSubviews.last { setCustomSpacing(14, after: last) }
        addArrangedSubview(label)
        addArrangedSubview(KeyCap(key))
    }
}

final class KeyCap: NSView {
    init(_ key: String) {
        super.init(frame: .zero)
        let label = NSTextField(labelWithString: key)
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            widthAnchor.constraint(equalTo: label.widthAnchor, constant: 12),
            heightAnchor.constraint(equalToConstant: 20),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.14).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }
}

/// Which page is being searched, at the start of the search bar.
final class PageChip: NSView {
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private var color = NSColor.controlAccentColor

    init() {
        super.init(frame: .zero)
        title.font = .systemFont(ofSize: 14, weight: .medium)
        title.textColor = .white
        icon.contentTintColor = .white
        icon.symbolConfiguration = .init(pointSize: 13, weight: .medium)
        let row = NSStackView(views: [icon, title])
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 11),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -13),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ page: LauncherPage) {
        title.stringValue = page.title
        icon.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil)
        color = page.color
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
    }
}

@MainActor
enum LauncherIcon {
    static func show(_ icon: LauncherItem.Icon, in view: NSImageView, size: CGFloat = 32) {
        switch icon {
        case .file(let path): view.image = file(path, size: size)
        case .symbol(let name): view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        case .badge(let name, let color): view.image = badge(name, color, size: size)
        case .color(let color): view.image = tile(size) { color.setFill(); $0.fill() }
        case .image(let path):
            let placeholder = badge("photo", .systemPurple, size: size)
            view.image = placeholder
            Task { [weak view] in
                let small = await Thumbnails.image(at: path, size: Int(size) * 2)
                // The view may show something else by now.
                if let small, let view, view.image === placeholder { view.image = small }
            }
        }
    }

    /// A white symbol on a colored tile.
    static func badge(_ name: String, _ color: NSColor, size: CGFloat) -> NSImage {
        let style = NSImage.SymbolConfiguration(pointSize: size * 0.44, weight: .semibold).applying(.init(paletteColors: [.white]))
        let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(style)
        return tile(size) { shape in
            NSGradient(starting: color.blended(withFraction: 0.18, of: .white) ?? color, ending: color)?.draw(in: shape, angle: -90)
            guard let symbol else { return }
            let scale = min(1, size * 0.62 / max(symbol.size.width, symbol.size.height))
            let fitted = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
            symbol.draw(in: NSRect(x: (size - fitted.width) / 2, y: (size - fitted.height) / 2, width: fitted.width, height: fitted.height))
        }
    }

    /// Leaves a small edge, like app icons have.
    private static func tile(_ size: CGFloat, draw: @escaping (NSBezierPath) -> Void) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let shape = rect.insetBy(dx: size * 0.06, dy: size * 0.06)
            draw(NSBezierPath(roundedRect: shape, xRadius: size * 0.22, yRadius: size * 0.22))
            return true
        }
    }

    /// Just the size shown. The icons macOS hands out include far larger versions.
    private static func file(_ path: String, size: CGFloat) -> NSImage? {
        let pixels = Int(size) * 2, bounds = NSRect(x: 0, y: 0, width: size, height: size)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        bitmap.size = bounds.size
        autoreleasepool {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            NSWorkspace.shared.icon(forFile: path).draw(in: bounds)
            NSGraphicsContext.restoreGraphicsState()
        }
        let image = NSImage(size: bounds.size)
        image.addRepresentation(bitmap)
        return image
    }
}
