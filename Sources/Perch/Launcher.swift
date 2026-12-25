import AppKit
import Carbon.HIToolbox
import LauncherKit

/// Decides what the launcher lists and what each row does.
@MainActor
final class Launcher: LauncherPanelDelegate {
    let clipboard = ClipboardRecorder()
    private let index = AppIndex()
    private let rates = RatesStore()
    private let commands: [LauncherItem]
    private lazy var panel = LauncherPanel(delegate: self)
    private var page = LauncherPage.all
    private var kind: ClipKind?
    private var fileSearch: Task<Void, Never>?
    /// What the Files tab lists now.
    private var files: [FileSearch.File] = []

    init(commands: [LauncherItem]) { self.commands = commands }

    func start(_ hotKeys: HotKeys) {
        clipboard.start()
        index.refresh()
        hotKeys.add(kVK_Space, modifiers: optionKey) { [weak self] isPressed in
            if isPressed { self?.toggle() }
        }
        hotKeys.add(kVK_ANSI_V, modifiers: optionKey) { [weak self] isPressed in
            if isPressed { self?.toggleClipboard() }
        }
    }

    func toggle() { toggle(.all) }
    func toggleClipboard() { toggle(.clipboard) }

    private func toggle(_ page: LauncherPage) {
        if panel.isVisible, self.page == page { return panel.close() }
        clipboard.check()  // something may have been copied a moment ago
        open(page)
        index.refresh { [weak self] in
            guard let self, self.panel.isVisible, self.page == .all else { return }
            self.search(self.panel.query)
        }
    }

    // MARK: Panel

    /// Whatever was typed stays when moving between pages.
    func open(_ page: LauncherPage) {
        self.page = page
        kind = nil
        files = []
        panel.open(page)
        search(panel.query)
    }

    /// A closed window would keep its drawings, icons and text in memory, so the next one starts fresh.
    func panelDidClose() {
        fileSearch?.cancel()
        files = []
        Task {
            guard !panel.isVisible else { return }
            autoreleasepool { panel = LauncherPanel(delegate: self) }
            Memory.giveBackSoon()
        }
    }

    func search(_ query: String) {
        fileSearch?.cancel()
        panel.filterTitle = page == .clipboard ? kind?.rawValue ?? "All Types" : nil
        panel.canClear = page == .clipboard && !clipboard.history.clips.isEmpty
        let query = page == .clipboard ? query : query.trimmingCharacters(in: .whitespaces)
        switch page {
        case .all: showAll(query)
        case .clipboard: panel.show(clipboardSections(query), whenEmpty: clipboardMessage(query))
        case .apps: showApps(query)
        case .files: showFiles(query)
        case .web: showWeb(query)
        }
    }

    /// Shift-Return, from any tab.
    func searchWeb(_ query: String) {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return }
        let match = SearchSite.match(query) ?? (SearchSite.all[0], query)
        guard let url = WebAddress.url(from: query) ?? match.site.url(for: match.query) else { return }
        panel.close()
        NSWorkspace.shared.open(url)
    }

    func filterMenu() -> NSMenu? {
        guard page == .clipboard else { return nil }
        let menu = NSMenu()
        for choice in [nil] + ClipKind.allCases.map(Optional.some) {
            let item = ActionItem(choice?.rawValue ?? "All Types") { [weak self] in
                guard let self else { return }
                self.kind = choice
                self.search(self.panel.query)
            }
            item.state = choice == kind ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    /// The second click is the confirmation, since this can't be undone.
    func clearMenu() -> NSMenu {
        let clips = clipboard.history.clips, pinned = clips.count { $0.isPinned }
        func clear(_ title: String, keepingPinned: Bool) -> NSMenuItem {
            let item = ActionItem(title) { [weak self] in
                guard let self else { return }
                clipboard.clear(keepingPinned: keepingPinned)
                search(panel.query)
            }
            item.image = NSImage(systemSymbolName: keepingPinned ? "pin" : "trash", accessibilityDescription: nil)
            return item
        }
        let menu = NSMenu()
        if pinned > 0, pinned < clips.count {
            menu.addItem(clear("Clear \(clips.count - pinned), Keep Pinned", keepingPinned: true))
        }
        menu.addItem(clear(clips.count == 1 ? "Clear 1 Item" : "Clear All \(clips.count) Items", keepingPinned: false))
        return menu
    }

    // MARK: All

    private func showAll(_ query: String) {
        if query.isEmpty {
            let pages = LauncherPage.allCases.dropFirst().map { page in
                var item = LauncherItem(title: page.title, subtitle: "", icon: .badge(page.symbol, page.color), action: "Open",
                                        closes: false) { [weak self] in self?.open(page) }
                item.shortcut = page.shortcut
                return item
            }
            return panel.showHome([
                .init(title: "Apps", style: .app, items: homeApps(limit: 8).map(item)),
                .init(title: "Recently Copied", style: .clip, items: recentClips(limit: 4)),
                .init(title: "Search In", style: .page, items: pages),
            ])
        }

        // An answer, address or "yt lofi" is exactly what was asked for, so it leads.
        var top = answers(query)
        if let item = addressItem(query) { top.append(item) }
        var sites = Array(SearchSite.all.prefix(2))
        if let (site, rest) = SearchSite.match(query), let item = webItem(site, rest) {
            top.append(item)
            sites = []
        }

        let foundApps = rankedApps(query).prefix(5)
        let foundCommands = commands.compactMap { command in
            Match.score(query, in: command.title).map { (score: $0 * 10, item: command) }
        }
        .sorted { $0.score > $1.score }.prefix(4)
        var local = [LauncherSection(title: "Apps", items: foundApps.map { item($0.app) })]
        let commandSection = LauncherSection(title: "Commands", items: foundCommands.map(\.item))
        local.insert(commandSection, at: (foundCommands.first?.score ?? 0) > (foundApps.first?.score ?? 0) ? 0 : 1)

        let clips = LauncherSection(title: "Clipboard", items: query.count < 2 ? [] :
            clipboard.history.search(query).prefix(3).map(item(clip:)), page: .clipboard)
        let web = LauncherSection(title: "Web", items: sites.compactMap { webItem($0, query) }, page: .web)
        let lead = [LauncherSection(title: "Result", items: top)] + local
        // Files arrive a moment later. When nothing else leads, the web does, so that
        // Return never changes meaning just as it's pressed.
        let leadsWithWeb = lead.allSatisfy(\.items.isEmpty)
        func sections(_ files: [FileSearch.File]) -> [LauncherSection] {
            let rest = [LauncherSection(title: "Files", items: files.map(item(file:)), page: .files), clips]
            return leadsWithWeb ? [web] + rest : lead + rest + [web]
        }
        panel.show(sections([]), whenEmpty: "No results")
        guard top.isEmpty else { return }
        findFiles(query, limit: 5) { [weak self] files in
            if !files.isEmpty { self?.panel.show(sections(files), whenEmpty: "No results", keepsSelection: true) }
        }
    }

    /// Often opened from here, then whatever is running, then a few everyone has. Not the app already in use.
    private func homeApps(limit: Int) -> [AppIndex.App] {
        let favorites = index.apps.filter { index.opens(of: $0) > 0 }.sorted { index.opens(of: $0) > index.opens(of: $1) }
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap { $0.bundleURL?.path }
        let others = running.compactMap { path in index.apps.first { $0.path == path } }
        let common = ["Safari", "Notes", "Calendar", "Photos", "Music", "App Store"].compactMap { name in
            index.apps.first { $0.name == name }
        }
        var seen = Set([NSWorkspace.shared.frontmostApplication?.bundleURL?.path].compactMap { $0 })
        return Array((favorites + others + common).filter { seen.insert($0.path).inserted }.prefix(limit))
    }

    private func rankedApps(_ query: String) -> [(score: Int, app: AppIndex.App)] {
        index.apps.compactMap { app in
            // Often-used apps win ties with others.
            Match.score(query, in: app.name).map { (score: $0 * 10 + min(index.opens(of: app) * 5, 100), app: app) }
        }
        .sorted { $0.score > $1.score }
    }

    // MARK: Applications

    private func showApps(_ query: String) {
        if !query.isEmpty {
            return panel.show([LauncherSection(items: rankedApps(query).map { item($0.app) })], whenEmpty: "No apps found")
        }
        let favorites = index.apps.filter { index.opens(of: $0) > 0 }
            .sorted { index.opens(of: $0) > index.opens(of: $1) }.prefix(5)
        panel.show([
            LauncherSection(title: "Often Opened", items: favorites.map(item)),
            LauncherSection(title: "All Apps", items: index.apps.map(item)),
        ], whenEmpty: "")
    }

    private func recentClips(limit: Int) -> [LauncherItem] {
        guard clipboard.isEnabled else { return [] }
        return clipboard.history.clips.prefix(limit).map(item(clip:))
    }

    // MARK: Files

    private func findFiles(_ query: String, limit: Int, then show: @escaping ([FileSearch.File]) -> Void) {
        guard query.count >= FileSearch.minimumLength else { return }
        fileSearch = Task {
            try? await Task.sleep(for: .milliseconds(120))  // wait for a pause in typing
            guard !Task.isCancelled else { return }
            let files = await FileSearch.find(query, limit: limit)
            if !Task.isCancelled { show(files) }
        }
    }

    private func showFiles(_ query: String) {
        func show(_ found: [FileSearch.File], title: String, whenEmpty text: String) {
            files = found
            panel.show([LauncherSection(title: title, items: found.map(item(file:)))], whenEmpty: text)
        }
        if query.isEmpty {
            show([], title: "", whenEmpty: "")
            fileSearch = Task {
                let recent = await FileSearch.recent(limit: 30)
                if !Task.isCancelled { show(recent, title: "Recently Opened", whenEmpty: "Type to search your files") }
            }
            return
        }
        // Until the search is done, only what still fits stays, so Return can't open the wrong file.
        let isLongEnough = query.count >= FileSearch.minimumLength
        show(files.filter { ($0.path as NSString).lastPathComponent.localizedStandardContains(query) }, title: "Files",
             whenEmpty: isLongEnough ? "Searching…" : "Keep typing to search your files")
        findFiles(query, limit: 50) { show($0, title: "Files", whenEmpty: "No files found") }
    }

    // MARK: Web

    private func showWeb(_ query: String) {
        let items: [LauncherItem]
        if query.isEmpty {
            items = SearchSite.all.map { site in
                var item = LauncherItem(title: site.name, subtitle: "", icon: Self.icon(site), action: "Open") {
                    if let url = site.home { NSWorkspace.shared.open(url) }
                }
                item.shortcut = "\(site.keyword) + space"
                return item
            }
        } else if let (site, rest) = SearchSite.match(query), let item = webItem(site, rest) {
            items = [item]
        } else {
            items = [addressItem(query)].compactMap { $0 } + SearchSite.all.compactMap { webItem($0, query) }
        }
        panel.show([LauncherSection(items: items)], whenEmpty: "")
    }

    private func addressItem(_ query: String) -> LauncherItem? {
        WebAddress.url(from: query).map { url in
            LauncherItem(title: "Open \(query)", subtitle: "", icon: .badge("globe", .systemIndigo), action: "Open") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private static func icon(_ site: SearchSite) -> LauncherItem.Icon {
        switch site.keyword {
        case "yt": .badge("play.fill", .systemRed)
        case "gh": .badge("chevron.left.forwardslash.chevron.right", .darkGray)
        case "w": .badge("book.fill", .systemGray)
        case "maps": .badge("map.fill", .systemGreen)
        default: .badge("magnifyingglass", .systemBlue)
        }
    }

    // MARK: Rows

    /// Sums and conversions.
    private func answers(_ query: String) -> [LauncherItem] {
        if let result = Calculator.evaluate(query) {
            return [answer(Calculator.format(result, grouped: true), copying: Calculator.format(result, grouped: false),
                           subtitle: query)]
        }
        let home = Locale.current.currency?.identifier ?? "USD"
        guard let result = Converter.convert(query, rates: rates.rates, home: home) else { return [] }
        if result.isCurrency {
            rates.refreshIfOld { [weak self] in
                guard let self, self.panel.isVisible, self.page == .all else { return }
                self.search(self.panel.query)
            }
        }
        guard let value = result.value else {
            let message = rates.didFail ? "Couldn't get exchange rates. Check your connection." : rates.source
            return [LauncherItem(title: message, subtitle: "", icon: .symbol("arrow.left.arrow.right"), actions: [])]
        }
        func text(_ amount: Double, _ unit: String, grouped: Bool = true) -> String {
            Converter.format(amount, isCurrency: result.isCurrency, grouped: grouped) + " " + unit
        }
        let source = result.isCurrency ? rates.source : "\(text(result.amount, result.from))"
        return [answer(text(value, result.to), copying: Converter.format(value, isCurrency: result.isCurrency, grouped: false),
                       subtitle: source)]
    }

    private func answer(_ title: String, copying text: String, subtitle: String) -> LauncherItem {
        var item = LauncherItem(title: title, subtitle: subtitle, icon: .badge("equal", .systemGreen), action: "Copy Result") {
            [clipboard] in clipboard.copy(text)
        }
        item.completion = title
        item.isLarge = true
        return item
    }

    private func webItem(_ site: SearchSite, _ query: String) -> LauncherItem? {
        guard let url = site.url(for: query) else { return nil }
        var item = LauncherItem(title: "Search \(site.name) for “\(query)”", subtitle: "", icon: Self.icon(site),
                                action: "Search") { NSWorkspace.shared.open(url) }
        item.completion = "Search \(site.name)"
        return item
    }

    private func item(_ app: AppIndex.App) -> LauncherItem {
        LauncherItem(title: app.name, subtitle: "", icon: .file(app.path), actions: [
            LauncherAction(title: "Open") { [index] in index.open(app) },
            Self.showInFinder([app.path], key: "\r"),
        ])
    }

    private func item(file: FileSearch.File) -> LauncherItem {
        let path = file.path
        let folder = ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
        return LauncherItem(title: (path as NSString).lastPathComponent, subtitle:
                                [file.changed?.formatted(date: .abbreviated, time: .omitted), folder].compactMap { $0 }.joined(separator: " · "),
                            icon: .file(path), actions: [
            LauncherAction(title: "Open") { NSWorkspace.shared.open(URL(filePath: path)) },
            Self.showInFinder([path], key: "\r"),
            LauncherAction(title: "Copy Path", key: "c", modifiers: [.control, .command]) { [clipboard] in clipboard.copy(path) },
        ], preview: .file(path), details: details(file: path),
                            origin: (.file(path), (path as NSString).lastPathComponent, folder))
    }

    private func details(file path: String) -> [(name: String, value: String)] {
        var details: [(name: String, value: String)] = []
        guard page == .files, let info = try? FileManager.default.attributesOfItem(atPath: path) else { return details }
        if info[.type] as? FileAttributeType == .typeRegular, let size = info[.size] as? Int64 {
            details.append(("Size", size.formatted(.byteCount(style: .file))))
        }
        if let date = info[.modificationDate] as? Date {
            details.append(("Changed", date.formatted(date: .abbreviated, time: .shortened)))
        }
        return details
    }

    private static func showInFinder(_ paths: [String], key: String) -> LauncherAction {
        LauncherAction(title: "Show in Finder", key: key, modifiers: .command) {
            NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(filePath: $0) })
        }
    }

    // MARK: Clipboard page

    /// Under Pinned, Today, Yesterday and Earlier.
    private func clipboardSections(_ query: String) -> [LauncherSection] {
        let titles = ["Pinned", "Today", "Yesterday", "Earlier"]
        let groups = Dictionary(grouping: clipboard.history.search(query, kind: kind)) { clip in
            if clip.isPinned { return 0 }
            if Calendar.current.isDateInToday(clip.date) { return 1 }
            return Calendar.current.isDateInYesterday(clip.date) ? 2 : 3
        }
        return titles.indices.map { LauncherSection(title: titles[$0], items: groups[$0, default: []].map(item(clip:))) }
    }

    private static let ages = {
        let ages = RelativeDateTimeFormatter()
        ages.unitsStyle = .short
        return ages
    }()

    private func item(clip: Clip) -> LauncherItem {
        let age = clip.date.timeIntervalSinceNow > -60 ? "Just now" : Self.ages.localizedString(for: clip.date, relativeTo: Date())
        return LauncherItem(title: clip.title, subtitle: [age, clip.app].compactMap { $0 }.joined(separator: " · "), icon: icon(clip), actions: actions(clip),
                            preview: preview(clip), details: details(clip), origin: origin(clip))
    }

    private func actions(_ clip: Clip) -> [LauncherAction] {
        let app = NSWorkspace.shared.frontmostApplication?.localizedName
        var actions = [
            LauncherAction(title: app.map { "Paste to \($0)" } ?? "Paste") { [weak self] in self?.paste(clip) },
            LauncherAction(title: "Copy", modifiers: .command) { [clipboard] in
                if !clipboard.copy(clip) { NSSound.beep() }
            },
        ]
        switch clip.content {
        case .files(let paths):
            actions += [
                LauncherAction(title: "Paste Path", modifiers: [.control, .command]) { [weak self] in
                    self?.paste(clip, asText: true)
                },
                LauncherAction(title: "Open", key: "o", modifiers: .command) {
                    paths.forEach { NSWorkspace.shared.open(URL(filePath: $0)) }
                },
                Self.showInFinder(paths, key: "f"),
            ]
        case .image(let file, _, _):
            let path = clipboard.imagePath(file)
            actions += [
                LauncherAction(title: "Open", key: "o", modifiers: .command) { NSWorkspace.shared.open(URL(filePath: path)) },
                Self.showInFinder([path], key: "f"),
            ]
        case .text(let text):
            if let url = WebAddress.url(from: text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                actions.append(LauncherAction(title: "Open in Browser", key: "o", modifiers: .command) {
                    NSWorkspace.shared.open(url)
                })
            }
        }
        actions += [
            LauncherAction(title: clip.isPinned ? "Unpin" : "Pin", key: ".", modifiers: .command, closes: false) { [weak self] in
                self?.change { $0.togglePin(clip) }
            },
            LauncherAction(title: "Delete", key: "x", modifiers: .control, closes: false) { [weak self] in
                self?.change { $0.remove(clip) }
            },
            LauncherAction(title: "Delete All Except Pinned", key: "x", modifiers: [.control, .shift], closes: false) { [weak self] in
                self?.change { $0.clear() }
            },
        ]
        return actions
    }

    private func change(_ edit: (ClipboardRecorder) -> Void) {
        edit(clipboard)
        if page == .clipboard {
            panel.show(clipboardSections(panel.query), whenEmpty: clipboardMessage(panel.query), keepsSelection: true)
        } else {
            search(panel.query)
        }
    }

    private func icon(_ clip: Clip) -> LauncherItem.Icon {
        switch clip.content {
        case .image(let file, _, _): .image(clipboard.imagePath(file))
        case .files(let paths): .file(paths[0])
        case .text(let text):
            switch clip.kind {
            case .color: color(text).map { .color($0) } ?? .badge("paintpalette.fill", .systemPink)
            case .link: .badge("link", .systemBlue)
            case .email: .badge("envelope.fill", .systemPink)
            default: .badge("text.alignleft", .systemGray)
            }
        }
    }

    private func preview(_ clip: Clip) -> LauncherItem.Preview {
        switch clip.content {
        case .image(let file, _, _): return .image(clipboard.imagePath(file))
        case .files(let paths): return .file(paths[0])
        case .text(let text):
            if let color = color(text) { return .color(color) }
            if clip.kind == .link, let url = WebAddress.url(from: text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return .link(url)
            }
            return .text(text)
        }
    }

    private func origin(_ clip: Clip) -> (icon: LauncherItem.Icon, title: String, subtitle: String) {
        let date = DateFormatter()
        date.dateStyle = .medium
        date.timeStyle = .short
        date.doesRelativeDateFormatting = true
        let when = date.string(from: clip.date)
        if case .files(let paths) = clip.content {
            let folder = ((paths[0] as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
            return (.file(paths[0]), clip.title, folder)
        }
        let app = clip.app.flatMap { name in index.apps.first { $0.name == name } }
        return (app.map { .file($0.path) } ?? icon(clip), clip.app.map { "Copied from \($0)" } ?? "Copied", when)
    }

    private func color(_ text: String) -> NSColor? {
        ColorCode(text.trimmingCharacters(in: .whitespacesAndNewlines))
            .map { NSColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: $0.alpha) }
    }

    private func details(_ clip: Clip) -> [(name: String, value: String)] {
        var details: [(name: String, value: String)] = []
        switch clip.content {
        case .text(let text):
            if let color = ColorCode(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                let parts = [color.red, color.green, color.blue].map { Int(($0 * 255).rounded()) }
                details = [("Hex", String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])),
                           ("RGB", parts.map(String.init).joined(separator: ", "))]
            } else if clip.kind == .text {
                let words = text.split(whereSeparator: \.isWhitespace).count, lines = text.split(whereSeparator: \.isNewline).count
                details = [("Words", words.formatted()), ("Characters", text.count.formatted())]
                if lines > 1 { details.append(("Lines", lines.formatted())) }
            }
        case .image(let file, let width, let height):
            details.append(("Dimensions", "\(width) × \(height)"))
            if let size = try? FileManager.default.attributesOfItem(atPath: clipboard.imagePath(file))[.size] as? Int64 {
                details.append(("Size", size.formatted(.byteCount(style: .file))))
            }
        case .files(let paths):
            if !FileManager.default.fileExists(atPath: paths[0]) {
                details.append(("Status", "Moved or deleted"))
            } else if paths.count > 1 {
                details.append(("Files", "\(paths.count)"))
            } else if let size = try? FileManager.default.attributesOfItem(atPath: paths[0])[.size] as? Int64 {
                details.append(("Size", size.formatted(.byteCount(style: .file))))
            }
            details.append(("Copied", clip.date.formatted(date: .abbreviated, time: .shortened)))
        }
        return details
    }

    private func clipboardMessage(_ query: String) -> String {
        if !clipboard.isEnabled { return "Clipboard history is turned off in Perch's menu" }
        if clipboard.isBlocked { return "Allow Perch to paste from other apps in System Settings, Privacy & Security" }
        if !query.isEmpty { return "No results" }
        return kind.map { "No \($0.rawValue.lowercased()) copied yet" } ?? "Things you copy will appear here"
    }

    /// Pastes into the app that was in use, or only copies if Perch lacks permission to press keys.
    private func paste(_ clip: Clip, asText: Bool = false) {
        guard clipboard.copy(clip, asText: asText) else { return NSSound.beep() }
        guard AXIsProcessTrusted() else { return }
        Task {
            // Let the other app's window take the keyboard back.
            try? await Task.sleep(for: .milliseconds(120))
            let source = CGEventSource(stateID: .privateState)
            for isDown in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: isDown)
                event?.flags = .maskCommand
                event?.post(tap: .cgSessionEventTap)
            }
        }
    }
}
