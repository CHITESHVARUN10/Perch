import Foundation

public enum ClipContent: Codable, Hashable, Sendable {
    case text(String)
    /// The name of a PNG in Perch's own folder.
    case image(file: String, width: Int, height: Int)
    /// Paths of files copied in Finder. Only their location is kept, not a copy.
    case files([String])
}

public enum ClipKind: String, CaseIterable, Sendable {
    case text = "Text", image = "Images", file = "Files", link = "Links", color = "Colors", email = "Emails"
}

public struct Clip: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let content: ClipContent
    public let app: String?
    public var date: Date
    public var isPinned = false

    public init(_ content: ClipContent, app: String?, date: Date) {
        id = UUID()
        self.content = content
        self.app = app
        self.date = date
    }

    private enum CodingKeys: CodingKey { case id, content, app, date, isPinned, text }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        // The first version only stored text.
        content = try values.decodeIfPresent(ClipContent.self, forKey: .content)
            ?? .text(values.decode(String.self, forKey: .text))
        app = try values.decodeIfPresent(String.self, forKey: .app)
        date = try values.decode(Date.self, forKey: .date)
        isPinned = try values.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(content, forKey: .content)
        try values.encodeIfPresent(app, forKey: .app)
        try values.encode(date, forKey: .date)
        try values.encode(isPinned, forKey: .isPinned)
    }

    var textLength: Int { if case .text(let text) = content { text.utf8.count } else { 0 } }

    public var kind: ClipKind {
        switch content {
        case .image: return .image
        case .files: return .file
        case .text(let text):
            guard text.utf8.count <= 2048 else { return .text }
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if ColorCode(text) != nil { return .color }
            if WebAddress.url(from: text) != nil { return .link }
            if text.wholeMatch(of: /[\w.+-]+@[\w-]+(\.[\w-]+)+/) != nil { return .email }
            return .text
        }
    }

    /// One line for the list.
    public var title: String {
        switch content {
        case .text(let text):
            let start = text.prefix(2000).drop { $0.isWhitespace }
            return String(start.prefix { !$0.isNewline }.prefix(200))
        case .image(_, let width, let height): return "Image, \(width) × \(height)"
        case .files(let paths):
            let first = paths.first.map { ($0 as NSString).lastPathComponent } ?? "File"
            return paths.count > 1 ? "\(first) and \(paths.count - 1) more" : first
        }
    }

    fileprivate func contains(_ word: Substring) -> Bool {
        if app?.localizedStandardContains(word) == true { return true }
        return switch content {
        case .text(let text): text.localizedStandardContains(word)
        case .image: title.localizedStandardContains(word)
        case .files(let paths): paths.contains { ($0 as NSString).lastPathComponent.localizedStandardContains(word) }
        }
    }
}

/// Recently copied things, newest first.
public struct ClipboardHistory: Codable, Sendable {
    public static let maximumCount = 500
    public static let maximumTextLength = 100_000
    /// All text together, since it stays in memory.
    public static let maximumTotalText = 4_000_000

    public private(set) var clips: [Clip] = []

    public init() {}

    /// Copying something again moves it to the top. Returns false if there was nothing to keep.
    @discardableResult
    public mutating func add(_ clip: Clip) -> Bool {
        switch clip.content {
        case .text(let text):
            guard text.utf8.count <= Self.maximumTextLength, text.contains(where: { !$0.isWhitespace }) else { return false }
        case .files(let paths): guard !paths.isEmpty else { return false }
        case .image: break
        }
        var clip = clip
        clip.isPinned = clips.contains { $0.content == clip.content && $0.isPinned }
        clips.removeAll { $0.content == clip.content }
        clips.insert(clip, at: 0)
        var total = clips.reduce(0) { $0 + $1.textLength }
        while clips.count > Self.maximumCount || total > Self.maximumTotalText,
              let last = clips.lastIndex(where: { !$0.isPinned }), last > 0 {
            total -= clips.remove(at: last).textLength
        }
        return true
    }

    /// Moves a clip that was used again to the top.
    public mutating func touch(_ id: UUID, at date: Date) {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return }
        var clip = clips.remove(at: index)
        clip.date = date
        clips.insert(clip, at: 0)
    }

    public mutating func togglePin(_ id: UUID) {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return }
        clips[index].isPinned.toggle()
    }

    public mutating func remove(_ id: UUID) { clips.removeAll { $0.id == id } }

    public mutating func clear(keepingPinned: Bool = true) { clips.removeAll { !(keepingPinned && $0.isPinned) } }

    /// Pinned clips first, then newest first.
    public func search(_ query: String, kind: ClipKind? = nil) -> [Clip] {
        let words = query.split(whereSeparator: \.isWhitespace)
        let found = clips.filter { clip in
            (kind == nil || clip.kind == kind) && words.allSatisfy { clip.contains($0) }
        }
        return found.filter(\.isPinned) + found.filter { !$0.isPinned }
    }

    public var imageFiles: Set<String> {
        Set(clips.compactMap { if case .image(let file, _, _) = $0.content { file } else { nil } })
    }

    public var oldestUnpinnedImage: UUID? {
        clips.last { !$0.isPinned && $0.kind == .image }?.id
    }
}

/// A color written as `#FF5733`, `#f53`, or `rgb(255, 87, 51)`.
public struct ColorCode: Equatable, Sendable {
    public let red, green, blue, alpha: Double

    public init?(_ text: String) {
        if let match = text.wholeMatch(of: /#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})/) {
            var digits = String(match.1)
            if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
            if digits.count == 6 { digits += "ff" }
            guard let value = UInt32(digits, radix: 16) else { return nil }
            func part(_ shift: UInt32) -> Double { Double(value >> shift & 0xFF) / 255 }
            (red, green, blue, alpha) = (part(24), part(16), part(8), part(0))
        } else if let match = text.lowercased()
            .wholeMatch(of: /rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*(?:,\s*([\d.]+)\s*)?\)/) {
            guard let r = Double(match.1), let g = Double(match.2), let b = Double(match.3), max(r, g, b) <= 255 else { return nil }
            (red, green, blue, alpha) = (r / 255, g / 255, b / 255, match.4.flatMap { Double($0) } ?? 1)
        } else {
            return nil
        }
    }
}
