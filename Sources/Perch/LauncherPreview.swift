import AVKit
import QuickLookThumbnailing

/// Shows the selected clip: text, a picture, a playable video, or a file.
@MainActor
final class LauncherPreview: NSView {
    private let text = NSTextView.scrollableTextView()
    private let image = NSImageView()
    private let swatch = NSBox()
    private let details = NSTextField(wrappingLabelWithString: "")
    private let play = NSButton()
    /// Made only when Play is pressed, since it needs a lot of memory.
    private var player: AVPlayerView?
    private var mediaPath: String?
    private var loading: Task<Void, Never>?

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        text.drawsBackground = false
        text.autohidesScrollers = true
        if let view = text.documentView as? NSTextView {
            view.isEditable = false
            view.drawsBackground = false
            view.font = .systemFont(ofSize: 13)
            view.textColor = .labelColor
        }
        image.imageScaling = .scaleProportionallyDown
        swatch.boxType = .custom
        swatch.cornerRadius = 14
        swatch.borderColor = .separatorColor
        details.maximumNumberOfLines = 5
        details.lineBreakMode = .byTruncatingMiddle
        play.title = "Play"
        play.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)
        play.imagePosition = .imageLeading
        play.bezelStyle = .glass
        play.controlSize = .large
        play.refusesFirstResponder = true
        play.target = self
        play.action = #selector(startPlaying)
        for view in [text, image, play, swatch, details] { addSubview(view) }
        clear()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        let area = bounds.insetBy(dx: 14, dy: 10)
        let height = details.stringValue.isEmpty ? 0 : min(details.sizeThatFits(NSSize(width: area.width, height: 200)).height, 100)
        details.frame = NSRect(x: area.minX, y: area.maxY - height, width: area.width, height: height)
        let content = NSRect(x: area.minX, y: area.minY, width: area.width, height: max(area.height - height - 10, 0))
        text.frame = content
        image.frame = content
        player?.frame = content
        let button = play.fittingSize
        play.frame = NSRect(x: content.midX - button.width / 2, y: content.midY - button.height / 2,
                            width: button.width, height: button.height)
        swatch.frame = NSRect(x: content.midX - 70, y: content.midY - 70, width: 140, height: 140)
    }

    func clear() {
        loading?.cancel()
        for view in [text, image, play, swatch] { view.isHidden = true }
        mediaPath = nil
        image.image = nil
        (text.documentView as? NSTextView)?.string = ""
        details.stringValue = ""
        player?.player?.pause()
        player?.removeFromSuperview()
        player = nil
    }

    func show(_ item: LauncherItem?) {
        clear()
        guard let item, let preview = item.preview else { return }
        details.attributedStringValue = Self.format(item.details)
        switch preview {
        case .text(let value):
            text.isHidden = false
            // Enough to recognize it; laying out more would be slow.
            (text.documentView as? NSTextView)?.string = String(value.prefix(20_000))
            text.documentView?.scroll(.zero)
        case .color(let color):
            swatch.isHidden = false
            swatch.fillColor = color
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

    @objc private func startPlaying() {
        guard let mediaPath else { return }
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.player = AVPlayer(url: URL(filePath: mediaPath))
        image.isHidden = true
        play.isHidden = true
        addSubview(view)
        player = view
        needsLayout = true
        view.player?.play()
    }

    private func load(_ make: @escaping @MainActor () async -> NSImage?) {
        image.isHidden = false
        loading = Task { [image] in
            let result = await make()
            if !Task.isCancelled { image.image = result }
        }
    }

    private static func format(_ details: [(name: String, value: String)]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for (index, detail) in details.enumerated() {
            let font = NSFont.systemFont(ofSize: 11)
            result.append(NSAttributedString(string: (index > 0 ? "\n" : "") + detail.name + "  ",
                                             attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]))
            result.append(NSAttributedString(string: detail.value, attributes: [.font: font, .foregroundColor: NSColor.labelColor]))
        }
        return result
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
        let request = QLThumbnailGenerator.Request(fileAt: URL(filePath: path), size: CGSize(width: size, height: size),
                                                   scale: 2, representationTypes: .all)
        let result = await withCheckedContinuation { (done: CheckedContinuation<CGImage?, Never>) in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { result, _ in
                done.resume(returning: result?.cgImage)
            }
        }
        if let result { return NSImage(cgImage: result, size: NSSize(width: result.width / 2, height: result.height / 2)) }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 128, height: 128)
        return icon
    }
}
