import AppKit
import CPrivate
import LauncherKit
import UniformTypeIdentifiers

/// Shows the selected item: where it came from, the thing itself, and facts about it.
@MainActor
final class LauncherPreview: NSView {
    private let originIcon = NSImageView()
    private let originTitle = NSTextField(labelWithString: "")
    private let originSubtitle = NSTextField(labelWithString: "")
    private let text = NSScrollView()
    private let image = NSImageView()
    private let caption = NSTextField(labelWithString: "")
    private let subcaption = NSTextField(wrappingLabelWithString: "")
    private let details = NSStackView()
    private let play = NSButton()
    /// Made only when Play is pressed, since it needs a lot of memory.
    private var player: NSView?
    private var mediaPath: String?
    private var loading: Task<Void, Never>?
    /// Behind the content. A copied color fills it.
    private var cardColor: NSColor?
    private var card = NSRect.zero

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        originTitle.font = .systemFont(ofSize: 13, weight: .semibold)
        originSubtitle.font = .systemFont(ofSize: 11)
        originSubtitle.textColor = .secondaryLabelColor
        for label in [originTitle, originSubtitle] { label.lineBreakMode = .byTruncatingMiddle }
        text.drawsBackground = false
        text.hasVerticalScroller = true
        text.autohidesScrollers = true
        // The newer text layout draws ahead, which starts macOS's graphics engine inside Perch and takes 60 MB.
        let view = NSTextView(usingTextLayoutManager: false)
        view.isEditable = false
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 9, height: 13)
        view.isVerticallyResizable = true
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.autoresizingMask = .width
        text.documentView = view
        image.imageScaling = .scaleProportionallyDown
        caption.alignment = .center
        caption.lineBreakMode = .byTruncatingMiddle
        subcaption.alignment = .center
        subcaption.font = .systemFont(ofSize: 12)
        subcaption.textColor = .secondaryLabelColor
        subcaption.maximumNumberOfLines = 4
        subcaption.lineBreakMode = .byCharWrapping
        details.spacing = 26
        details.alignment = .top
        play.title = "Play"
        play.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)
        play.imagePosition = .imageLeading
        play.bezelStyle = .glass
        play.controlSize = .large
        play.refusesFirstResponder = true
        play.target = self
        play.action = #selector(startPlaying)
        for view in [originIcon, originTitle, originSubtitle, text, image, caption, subcaption, play, details] { addSubview(view) }
        clear()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        let width = bounds.width - 12
        originIcon.frame = NSRect(x: 2, y: 4, width: 34, height: 34)
        originTitle.frame = NSRect(x: 44, y: 4, width: width - 44, height: 17)
        originSubtitle.frame = NSRect(x: 44, y: 21, width: width - 44, height: 15)
        details.frame = NSRect(origin: NSPoint(x: 4, y: bounds.height - 34), size: details.fittingSize)
        card = NSRect(x: 0, y: 46, width: width, height: max(bounds.height - 46 - 44, 0))
        text.frame = card
        image.frame = card.insetBy(dx: 10, dy: 10)
        player?.frame = card
        if caption.isHidden == false, subcaption.isHidden == false {
            image.frame = NSRect(x: card.midX - 32, y: card.midY - 78, width: 64, height: 64)
            caption.frame = NSRect(x: card.minX + 16, y: card.midY, width: width - 32, height: 28)
            subcaption.frame = NSRect(x: card.minX + 24, y: card.midY + 32, width: width - 48, height: 64)
        } else {
            caption.frame = NSRect(x: card.minX + 16, y: card.midY - 17, width: width - 32, height: 34)
        }
        let button = play.fittingSize
        play.frame = NSRect(x: card.midX - button.width / 2, y: card.midY - button.height / 2,
                            width: button.width, height: button.height)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !originTitle.stringValue.isEmpty else { return }
        (cardColor ?? NSColor.labelColor.withAlphaComponent(0.06)).setFill()
        NSBezierPath(roundedRect: card, xRadius: 16, yRadius: 16).fill()
    }

    func clear() {
        loading?.cancel()
        for view in [text, image, caption, subcaption, play] { view.isHidden = true }
        mediaPath = nil
        cardColor = nil
        image.image = nil
        originIcon.image = nil
        originTitle.stringValue = ""
        originSubtitle.stringValue = ""
        (text.documentView as? NSTextView)?.string = ""
        details.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let player {
            MediaPlayerStop(player)
            player.removeFromSuperview()
        }
        player = nil
        needsDisplay = true
    }

    func show(_ item: LauncherItem?) {
        clear()
        guard let item, let preview = item.preview, let origin = item.origin else { return }
        LauncherIcon.show(origin.icon, in: originIcon, size: 34)
        originTitle.stringValue = origin.title
        originSubtitle.stringValue = origin.subtitle
        for detail in item.details { details.addArrangedSubview(Self.column(detail.name, detail.value)) }
        switch preview {
        case .text(let value):
            text.isHidden = false
            // Enough to recognize it; laying out more would be slow.
            (text.documentView as? NSTextView)?.textStorage?.setAttributedString(Self.format(String(value.prefix(20_000))))
            text.documentView?.scroll(.zero)
        case .color(let color):
            cardColor = color
            caption.isHidden = false
            caption.stringValue = item.title
            caption.font = .monospacedSystemFont(ofSize: 26, weight: .semibold)
            caption.textColor = color.readableText
        case .link(let url):
            for view in [image, caption, subcaption] { view.isHidden = false }
            LauncherIcon.show(item.icon, in: image, size: 64)
            caption.stringValue = url.shortHost
            caption.font = .systemFont(ofSize: 20, weight: .semibold)
            caption.textColor = .labelColor
            subcaption.stringValue = url.absoluteString
        case .image(let path): load { await Thumbnails.image(at: path, size: 1000) }
        case .file(let path):
            let type = UTType(filenameExtension: (path as NSString).pathExtension)
            if type?.conforms(to: .audiovisualContent) == true, FileManager.default.fileExists(atPath: path) {
                mediaPath = path
                play.isHidden = false
            }
            load { await Thumbnails.file(at: path, size: 500) }
        }
        needsLayout = true
    }

    /// Large for a few words, comfortable for paragraphs, fixed-width for code.
    private static func format(_ value: String) -> NSAttributedString {
        let isShort = value.count <= 60 && !value.contains(where: \.isNewline)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = isShort ? 2 : 4
        style.paragraphSpacing = 5
        var font = NSFont.systemFont(ofSize: isShort ? 21 : 14, weight: isShort ? .medium : .regular)
        if CodeGuess.isCode(value) {
            font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            style.paragraphSpacing = 0
        }
        return NSAttributedString(string: value, attributes: [.font: font, .paragraphStyle: style, .foregroundColor: NSColor.labelColor])
    }

    private static func column(_ name: String, _ value: String) -> NSView {
        let title = NSTextField(labelWithString: name), text = NSTextField(labelWithString: value)
        title.font = .systemFont(ofSize: 10, weight: .medium)
        title.textColor = .secondaryLabelColor
        text.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let column = NSStackView(views: [title, text])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 1
        return column
    }

    @objc private func startPlaying() {
        guard let mediaPath, let view = MediaPlayerCreate(URL(filePath: mediaPath)) else { return NSSound.beep() }
        image.isHidden = true
        play.isHidden = true
        addSubview(view)
        player = view
        needsLayout = true
    }

    private func load(_ make: @escaping @MainActor () async -> NSImage?) {
        image.isHidden = false
        loading = Task { [image] in
            let result = await make()
            if !Task.isCancelled { image.image = result }
        }
    }
}

/// Small versions of pictures, so full-size ones never stay in memory.
enum Thumbnails {
    @MainActor
    static func image(at path: String, size: Int) async -> NSImage? {
        let image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let source = CGImageSourceCreateWithURL(URL(filePath: path) as CFURL,
                                                          [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: size,
            ] as CFDictionary)
        }.value
        return image.map { NSImage(cgImage: $0, size: NSSize(width: $0.width / 2, height: $0.height / 2)) }
    }

    @MainActor
    static func file(at path: String, size: CGFloat) async -> NSImage? {
        let result = await withCheckedContinuation { (done: CheckedContinuation<CGImage?, Never>) in
            MediaThumbnail(URL(filePath: path), size) { done.resume(returning: $0) }
        }
        if let result { return NSImage(cgImage: result, size: NSSize(width: result.width / 2, height: result.height / 2)) }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 128, height: 128)
        return icon
    }
}
