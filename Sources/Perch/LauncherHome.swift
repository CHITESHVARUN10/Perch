import AppKit

/// What the launcher shows before anything is typed: apps, latest copies, and places to search.
@MainActor
final class LauncherHome: NSView {
    struct Row {
        enum Style { case app, clip, page }
        let title: String
        let style: Style
        let items: [LauncherItem]
    }

    var onRun: (LauncherItem) -> Void = { _ in }
    var onSelect: () -> Void = {}
    private var rows: [[HomeTile]] = []
    private var chosen = (row: 0, column: 0)
    private static let margin: CGFloat = 16

    override var isFlipped: Bool { true }

    var selected: LauncherItem? { rows.isEmpty ? nil : rows[chosen.row][chosen.column].item }

    /// Lays everything out for `width` and sets the height to fit.
    func show(_ content: [Row], width: CGFloat) {
        subviews.forEach { $0.removeFromSuperview() }
        rows = []
        chosen = (0, 0)
        var y: CGFloat = 12
        for row in content where !row.items.isEmpty {
            let (columns, height, gap): (CGFloat, CGFloat, CGFloat) = switch row.style {
            case .app: (8, 84, 0)
            case .clip: (4, 112, 10)
            case .page: (4, 48, 10)
            }
            let heading = NSTextField(labelWithString: row.title)
            heading.font = .systemFont(ofSize: 11, weight: .semibold)
            heading.textColor = .secondaryLabelColor
            heading.frame = NSRect(x: Self.margin + 4, y: y, width: 300, height: 16)
            addSubview(heading)
            y += 23
            let tileWidth = (width - 2 * Self.margin - gap * (columns - 1)) / columns
            rows.append(row.items.prefix(Int(columns)).enumerated().map { column, item in
                let frame = NSRect(x: Self.margin + CGFloat(column) * (tileWidth + gap), y: y, width: tileWidth, height: height)
                let tile: HomeTile = switch row.style {
                case .app: AppTile(item, frame: frame)
                case .clip: ClipTile(item, frame: frame)
                case .page: PageTile(item, frame: frame)
                }
                tile.onClick = { [weak self] in self?.onRun(item) }
                addSubview(tile)
                return tile
            })
            y += height + 14
        }
        setFrameSize(NSSize(width: width, height: y + 2))
        rows.first?.first?.isChosen = true
    }

    func clear() {
        subviews.forEach { $0.removeFromSuperview() }
        rows = []
    }

    func move(across: Int, down: Int) {
        guard !rows.isEmpty else { return }
        let old = rows[chosen.row], oldX = old[chosen.column].frame.midX
        old[chosen.column].isChosen = false
        if down != 0 {
            chosen.row = min(max(chosen.row + down, 0), rows.count - 1)
            // Straight up or down, even between rows of different widths.
            let tiles = rows[chosen.row]
            chosen.column = tiles.indices.min { abs(tiles[$0].frame.midX - oldX) < abs(tiles[$1].frame.midX - oldX) } ?? 0
        } else {
            chosen.column = (chosen.column + across + old.count) % old.count
        }
        rows[chosen.row][chosen.column].isChosen = true
        onSelect()
    }
}

@MainActor
private class HomeTile: NSView {
    let item: LauncherItem
    var onClick: () -> Void = {}
    var isChosen = false { didSet { needsDisplay = true } }
    private var isHovered = false { didSet { needsDisplay = true } }
    /// How visible the tile is when it isn't chosen.
    var restingAlpha: CGFloat { 0.07 }

    init(_ item: LauncherItem, frame: NSRect) {
        self.item = item
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityLabel(item.title)
        toolTip = item.title
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor, frame: NSRect,
               lines: Int = 1, alignment: NSTextAlignment = .left) {
        let label = lines == 1 ? NSTextField(labelWithString: text) : NSTextField(wrappingLabelWithString: text)
        label.isSelectable = false
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.alignment = alignment
        label.maximumNumberOfLines = lines
        label.lineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
        label.cell?.truncatesLastVisibleLine = true
        label.frame = frame
        addSubview(label)
    }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(isChosen ? 0.18 : isHovered ? 0.12 : restingAlpha).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14).fill()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // The labels inside shouldn't take clicks.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick() }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityPerformPress() -> Bool { onClick(); return true }
}

private final class AppTile: HomeTile {
    override var restingAlpha: CGFloat { 0 }

    override init(_ item: LauncherItem, frame: NSRect) {
        super.init(item, frame: frame)
        let icon = NSImageView(frame: NSRect(x: (frame.width - 48) / 2, y: 8, width: 48, height: 48))
        LauncherIcon.show(item.icon, in: icon, size: 48)
        addSubview(icon)
        label(item.title, size: 11, frame: NSRect(x: 2, y: 61, width: frame.width - 4, height: 15), alignment: .center)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

private final class PageTile: HomeTile {
    override init(_ item: LauncherItem, frame: NSRect) {
        super.init(item, frame: frame)
        let icon = NSImageView(frame: NSRect(x: 9, y: 9, width: 30, height: 30))
        LauncherIcon.show(item.icon, in: icon, size: 30)
        addSubview(icon)
        label(item.title, size: 13, weight: .medium, frame: NSRect(x: 47, y: 16, width: frame.width - 82, height: 17))
        label(item.shortcut, size: 12, color: .tertiaryLabelColor, frame: NSRect(x: frame.width - 40, y: 16, width: 30, height: 16),
              alignment: .right)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

/// A copied thing, drawn as what it is.
private final class ClipTile: HomeTile {
    override init(_ item: LauncherItem, frame: NSRect) {
        super.init(item, frame: frame)
        let inside = NSRect(x: 11, y: 10, width: frame.width - 22, height: frame.height - 38)
        switch item.preview {
        case .image(let path):
            let picture = FillingImage(frame: NSRect(x: 5, y: 5, width: frame.width - 10, height: frame.height - 33))
            addSubview(picture)
            Task { [weak picture] in picture?.image = await Thumbnails.image(at: path, size: 480) }
        case .color(let color):
            let swatch = FillingImage(frame: NSRect(x: 5, y: 5, width: frame.width - 10, height: frame.height - 33))
            swatch.fill = color
            addSubview(swatch)
            label(item.title, size: 13, weight: .semibold, color: color.readableText,
                  frame: NSRect(x: 11, y: 30, width: frame.width - 22, height: 18), alignment: .center)
        case .link(let url):
            let icon = NSImageView(frame: NSRect(x: 10, y: 10, width: 26, height: 26))
            LauncherIcon.show(item.icon, in: icon, size: 26)
            addSubview(icon)
            label(url.shortHost, size: 13, weight: .semibold, frame: NSRect(x: 11, y: 42, width: inside.width, height: 17))
            label(url.path(percentEncoded: false), size: 11, color: .secondaryLabelColor,
                  frame: NSRect(x: 11, y: 60, width: inside.width, height: 15))
        case .file:
            let icon = NSImageView(frame: NSRect(x: (frame.width - 44) / 2, y: 10, width: 44, height: 44))
            LauncherIcon.show(item.icon, in: icon, size: 44)
            addSubview(icon)
            label(item.title, size: 12, weight: .medium, frame: NSRect(x: 11, y: 60, width: inside.width, height: 16), alignment: .center)
        case .text(let text):
            let start = text.prefix(400).split(whereSeparator: \.isNewline).joined(separator: "\n")
            label(start, size: 12, frame: inside, lines: 4)
        case nil: break
        }
        label(item.subtitle, size: 10, color: .secondaryLabelColor, frame: NSRect(x: 11, y: frame.height - 21, width: inside.width, height: 14))
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

/// A rounded picture that fills its frame, cropping what doesn't fit.
private final class FillingImage: NSView {
    var image: NSImage? { didSet { needsDisplay = true } }
    var fill = NSColor.labelColor.withAlphaComponent(0.06)

    override func draw(_ dirtyRect: NSRect) {
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).addClip()
        fill.setFill()
        bounds.fill()
        guard let image, image.size.width > 0, image.size.height > 0 else { return }
        let scale = max(bounds.width / image.size.width, bounds.height / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        // The top of a tall screenshot says more than its middle.
        image.draw(in: NSRect(x: (bounds.width - size.width) / 2, y: bounds.height - size.height, width: size.width, height: size.height))
    }
}

extension NSColor {
    /// Black or white, whichever is easier to read on this color.
    var readableText: NSColor {
        guard let rgb = usingColorSpace(.sRGB) else { return .labelColor }
        return 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent > 0.6 ? .black : .white
    }
}

extension URL {
    var shortHost: String {
        let host = host() ?? absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
