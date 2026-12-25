import AppKit

/// Everything, or one kind of thing. The numbers are the ⌘ shortcuts, in the same order as Spotlight's.
enum LauncherPage: Int, CaseIterable {
    case all, apps, files, web, clipboard

    var title: String {
        switch self {
        case .all: "Everything"
        case .apps: "Apps"
        case .files: "Files"
        case .web: "Web"
        case .clipboard: "Clipboard"
        }
    }

    var symbol: String {
        switch self {
        case .all: "magnifyingglass"
        case .apps: "square.grid.2x2"
        case .files: "folder"
        case .web: "globe"
        case .clipboard: "doc.on.clipboard"
        }
    }

    var color: NSColor {
        switch self {
        case .all: .controlAccentColor
        case .apps: .systemBlue
        case .files: .systemTeal
        case .web: .systemIndigo
        case .clipboard: .systemOrange
        }
    }

    var placeholder: String {
        switch self {
        case .all: "Search or Calculate"
        case .apps: "Search Apps"
        case .files: "Search Files"
        case .web: "Search the Web or Type an Address"
        case .clipboard: "Search Things You Copied"
        }
    }

    /// Typed before a space to search only this, as in "f invoice".
    var letter: String? {
        switch self {
        case .files: "f"
        case .web: "s"
        case .clipboard: "c"
        case .all, .apps: nil
        }
    }

    var hasPreview: Bool { self == .clipboard || self == .files }
    var shortcut: String { "⌘\(rawValue)" }
}

/// Rows under one heading. `page` is the tab that has more of the same.
struct LauncherSection {
    var title = ""
    let items: [LauncherItem]
    var page: LauncherPage?
}

/// Something that can be done with a row, by a shortcut or from the ⌘K menu.
struct LauncherAction {
    let title: String
    var key = "\r"
    var modifiers: NSEvent.ModifierFlags = []
    var closes = true
    let run: @MainActor () -> Void
}

/// One row in the launcher. The first action is what Return does.
struct LauncherItem {
    enum Icon { case file(String), image(String), symbol(String), badge(String, NSColor), color(NSColor) }
    enum Preview { case text(String), link(URL), image(String), file(String), color(NSColor) }

    let title: String
    /// A second line, or empty.
    let subtitle: String
    let icon: Icon
    let actions: [LauncherAction]
    var preview: Preview?
    var details: [(name: String, value: String)] = []
    /// Where it came from, shown above the preview.
    var origin: (icon: Icon, title: String, subtitle: String)?
    /// For answers, which should be readable at a glance.
    var isLarge = false
    /// Shown at the end of the row.
    var shortcut = ""
    /// Shown after what was typed, instead of the first action's name.
    var completion: String?
}

extension LauncherItem {
    init(title: String, subtitle: String, icon: Icon, action: String = "Run", closes: Bool = true,
         run: @escaping @MainActor () -> Void) {
        self.init(title: title, subtitle: subtitle, icon: icon,
                  actions: [LauncherAction(title: action, closes: closes, run: run)])
    }
}
