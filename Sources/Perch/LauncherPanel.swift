import AppKit
import Carbon.HIToolbox

@MainActor
protocol LauncherPanelDelegate: AnyObject {
    func search(_ query: String)
    func open(_ page: LauncherPage)
    func searchWeb(_ query: String)
    func panelDidClose()
    func filterMenu() -> NSMenu?
}

/// The launcher's window: a search bar, with results floating below it. The app behind it stays active.
@MainActor
final class LauncherPanel: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private static let width: CGFloat = 720
    private static let barHeight: CGFloat = 60
    private static let gap: CGFloat = 10
    private static let maximumHeight: CGFloat = 470
    /// Room around the glass for its shadow.
    private static let margin: CGFloat = 24
    private static let listWidth: CGFloat = 300
    private static let rowHeight: CGFloat = 50
    private static let headingHeight: CGFloat = 30

    private enum Row { case heading(LauncherSection), item(LauncherItem) }

    private unowned let delegate: any LauncherPanelDelegate
    private var rows: [Row] = []
    private var page = LauncherPage.all
    private var isUpdating = false
    /// What was typed before the last change, to notice "f" becoming "f ".
    private var lastQuery = ""
    private var cameByLetter = false

    private let bar = NSGlassEffectView()
    private let barContent = FlippedView()
    private let searchIcon = NSImageView()
    private let chip = PageChip()
    private let field = NSTextField()
    private let completion = NSTextField(labelWithString: "")
    private let topIcon = NSImageView()
    private let filter = NSButton()

    private let results = NSGlassEffectView()
    private let resultsContent = FlippedView()
    private let message = NSTextField(labelWithString: "")
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let preview = LauncherPreview()
    private let hints = KeyHints()
    private let content = FlippedView()
    private lazy var window = makeWindow()

    init(delegate: any LauncherPanelDelegate) { self.delegate = delegate }

    private(set) var isVisible = false
    var query: String { field.stringValue }

    var filterTitle: String? {
        didSet {
            filter.isHidden = filterTitle == nil
            filter.title = (filterTitle ?? "") + "  ⌘P"
        }
    }

    // MARK: Showing

    func open(_ page: LauncherPage) {
        let window = window
        self.page = page
        cameByLetter = false
        chip.show(page)
        field.placeholderString = page.placeholder
        guard !isVisible else { return }
        isVisible = true
        setQuery("")
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: (area.midX - window.frame.width / 2).rounded(),
                                          y: (area.maxY - area.height * 0.14 + Self.margin - window.frame.height).rounded()))
        }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)
    }

    private func setQuery(_ text: String) {
        field.stringValue = text
        lastQuery = text
        field.currentEditor()?.selectedRange = NSRange(location: text.utf16.count, length: 0)
    }

    func close() {
        guard isVisible else { return }
        isVisible = false
        window.orderOut(nil)
        preview.clear()
        delegate.panelDidClose()
    }

    /// `keepsSelection` is for when the same list changed, rather than a new search.
    func show(_ sections: [LauncherSection], whenEmpty text: String, keepsSelection: Bool = false) {
        let oldTitle = keepsSelection ? selected?.title : nil
        let oldRow = keepsSelection ? table.selectedRow : 0
        isUpdating = true
        rows = sections.filter { !$0.items.isEmpty }.flatMap { ($0.title.isEmpty ? [] : [.heading($0)]) + $0.items.map(Row.item) }
        table.reloadData()
        message.stringValue = rows.isEmpty ? text : ""
        // The same item if it's still there, otherwise whatever took its place.
        let same = rows.indices.filter { row in oldTitle != nil && item(at: row)?.title == oldTitle }
            .min { abs($0 - oldRow) < abs($1 - oldRow) }
        if let row = same ?? nearestItem(to: oldRow) { select(row) }
        isUpdating = false
        layout()
        selectionChanged()
        window.display()
    }

    private func item(at row: Int) -> LauncherItem? {
        if rows.indices.contains(row), case .item(let item) = rows[row] { item } else { nil }
    }

    private var selected: LauncherItem? { item(at: table.selectedRow) }

    private func nearestItem(to row: Int) -> Int? {
        rows.indices.filter { item(at: $0) != nil }.min { abs($0 - row) < abs($1 - row) }
    }

    private func select(_ row: Int) {
        table.selectRowIndexes([row], byExtendingSelection: false)
        // Shows the heading too when it's just above.
        if row > 0, item(at: row - 1) == nil { table.scrollRowToVisible(row - 1) }
        table.scrollRowToVisible(row)
    }

    /// The window never changes size; only the glass inside it does.
    private func layout() {
        let width = Self.width, height = Self.barHeight, margin = Self.margin
        bar.frame = NSRect(x: margin, y: margin, width: width, height: height)
        searchIcon.isHidden = page != .all
        chip.isHidden = page == .all
        searchIcon.frame = NSRect(x: 20, y: 17, width: 26, height: 26)
        let chipSize = chip.fittingSize
        chip.frame = NSRect(x: 14, y: (height - 32) / 2, width: chipSize.width, height: 32)
        let start = page == .all ? 58 : chip.frame.maxX + 10
        filter.sizeToFit()
        filter.frame.origin = NSPoint(x: width - 18 - filter.frame.width, y: (height - filter.frame.height) / 2)
        topIcon.frame = NSRect(x: width - 50, y: (height - 34) / 2, width: 34, height: 34)
        let end = filter.isHidden ? topIcon.frame.minX : filter.frame.minX
        field.frame = NSRect(x: start, y: 15, width: end - start - 10, height: 30)

        let list = rows.indices.reduce(0) { $0 + tableView(table, heightOfRow: $1) } + 16
        let total = page.hasPreview ? Self.maximumHeight : rows.isEmpty ? 56 : min(list, Self.maximumHeight)
        results.isHidden = rows.isEmpty && message.stringValue.isEmpty && !page.hasPreview
        results.frame = NSRect(x: margin, y: margin + height + Self.gap, width: width, height: total)
        scroll.frame = NSRect(x: 8, y: 8, width: (page.hasPreview ? Self.listWidth : width) - 16, height: total - 16)
        table.tableColumns[0].width = scroll.contentSize.width
        preview.isHidden = !page.hasPreview
        hints.isHidden = !page.hasPreview
        preview.frame = NSRect(x: Self.listWidth, y: 8, width: width - Self.listWidth - 8, height: total - 52)
        let hintSize = hints.fittingSize
        hints.frame = NSRect(x: width - 18 - hintSize.width, y: total - 36, width: hintSize.width, height: 22)
        message.frame = NSRect(x: 20, y: total / 2 - 10, width: width - 40, height: 20)
    }

    private func selectionChanged() {
        let item = selected
        if page.hasPreview {
            preview.show(item)
            hints.show(item)
            hints.frame.size.width = hints.fittingSize.width
            hints.frame.origin.x = Self.width - 18 - hints.frame.width
        } else {
            table.enumerateAvailableRowViews { view, row in
                (view.view(atColumn: 0) as? LauncherCell)?.isChosen = row == self.table.selectedRow
            }
        }
        showCompletion()
    }

    /// Finishes what was typed with what Return would do, as in "spo" and "tify — Open".
    private func showCompletion() {
        topIcon.image = nil
        completion.stringValue = ""
        guard !query.isEmpty, let item = selected, let action = item.actions.first else { return }
        if filter.isHidden { LauncherIcon.show(item.icon, in: topIcon) }
        let isStart = item.title.lowercased().hasPrefix(query.lowercased())
        let rest = isStart ? String(item.title.dropFirst(query.count).prefix(60)) : ""
        completion.stringValue = rest + " — " + (item.completion ?? action.title)
        let typed = (query as NSString).size(withAttributes: [.font: field.font!]).width
        let x = field.frame.minX + 2 + typed, room = field.frame.maxX - x
        completion.isHidden = room < 60
        completion.frame = NSRect(x: x, y: field.frame.minY, width: max(room, 0), height: field.frame.height)
    }

    private func nextPage(_ change: Int) -> LauncherPage {
        let count = LauncherPage.allCases.count
        return LauncherPage(rawValue: (page.rawValue + change + count) % count) ?? .all
    }

    // MARK: Actions

    private func run(_ action: LauncherAction?) {
        guard let action else { return }
        if action.closes { close() }
        action.run()
    }

    private func moveSelection(by change: Int) {
        let choices = rows.indices.filter { item(at: $0) != nil }
        guard let index = choices.firstIndex(of: table.selectedRow) else { return }
        select(choices[(index + change + choices.count) % choices.count])
    }

    private func showActions() {
        guard let actions = selected?.actions, !actions.isEmpty else { return }
        let menu = NSMenu()
        for action in actions {
            let item = ActionItem(action.title) { [weak self] in self?.run(action) }
            item.keyEquivalent = action.key
            item.keyEquivalentModifierMask = action.modifiers
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: results.frame.maxX - 240, y: min(results.frame.minY + 60, results.frame.maxY)), in: content)
    }

    @objc private func showFilter() {
        delegate.filterMenu()?.popUp(positioning: nil, at: NSPoint(x: 0, y: filter.bounds.maxY + 4), in: filter)
    }

    /// Sees every key before the search field does. Returns true if it was used.
    private func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch (flags, Int(event.keyCode)) {
        case ([], kVK_Tab): delegate.open(nextPage(1))
        case (.shift, kVK_Tab): delegate.open(nextPage(-1))
        // With text, the arrows move within it.
        case ([], kVK_RightArrow) where query.isEmpty: delegate.open(nextPage(1))
        case ([], kVK_LeftArrow) where query.isEmpty: delegate.open(nextPage(-1))
        case ([], kVK_UpArrow): moveSelection(by: -1)
        case ([], kVK_DownArrow): moveSelection(by: 1)
        case ([], kVK_Escape): close()
        case ([], kVK_Delete) where query.isEmpty && page != .all:
            // Undoes "f " when it was meant as text.
            if cameByLetter, let letter = page.letter { setQuery(letter + " ") }
            delegate.open(.all)
        case (.shift, kVK_Return) where !query.isEmpty: delegate.searchWeb(query)
        case ([], kVK_Return), ([], kVK_ANSI_KeypadEnter):
            // Return also confirms text in input methods such as Japanese.
            if (field.currentEditor() as? NSTextView)?.hasMarkedText() == true { return false }
            run(selected?.actions.first)
        case (.command, _) where key == "k": showActions()
        case (.command, _) where key == "p" && filterTitle != nil: showFilter()
        case (.command, _) where Int(key).flatMap(LauncherPage.init) != nil:
            delegate.open(LauncherPage(rawValue: Int(key)!)!)
        default:
            guard !flags.isEmpty, let action = selected?.actions.dropFirst().first(where: { $0.modifiers == flags && $0.key == key })
            else { return false }
            run(action)
        }
        return true
    }

    func controlTextDidChange(_ notification: Notification) {
        let last = lastQuery
        lastQuery = query
        if page == .all, query.count == 2, query.hasSuffix(" "), query.hasPrefix(last),
           let page = LauncherPage.allCases.first(where: { $0.letter == last.lowercased() }) {
            setQuery("")
            delegate.open(page)
            cameByLetter = true
            return
        }
        delegate.search(query)
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    // With a preview, a click only selects, so there's a chance to look first.
    @objc private func clicked() {
        guard rows.indices.contains(table.clickedRow) else { return }
        if case .heading(let section) = rows[table.clickedRow] {
            if let page = section.page { delegate.open(page) }
        } else if !page.hasPreview {
            run(selected?.actions.first)
        }
    }

    @objc private func doubleClicked() {
        if page.hasPreview, item(at: table.clickedRow) != nil { run(selected?.actions.first) }
    }

    // MARK: List

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        item(at: row) == nil ? Self.headingHeight : Self.rowHeight
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { item(at: row) != nil }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .heading(let section):
            let cell = reuse(LauncherHeading.self) { LauncherHeading() }
            cell.show(section)
            return cell
        case .item(let item):
            let cell = reuse(LauncherCell.self) { LauncherCell() }
            cell.show(item, hasHints: !page.hasPreview)
            cell.isChosen = row == table.selectedRow
            return cell
        }
    }

    private func reuse<Cell: NSView>(_ type: Cell.Type, make: () -> Cell) -> Cell {
        let id = NSUserInterfaceItemIdentifier("\(type)")
        let cell = table.makeView(withIdentifier: id, owner: nil) as? Cell ?? make()
        cell.identifier = id
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { LauncherRow() }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if !isUpdating, isVisible { selectionChanged() }
    }

    // MARK: Window

    private func makeWindow() -> NSPanel {
        let size = NSSize(width: Self.width + 2 * Self.margin,
                          height: Self.barHeight + Self.gap + Self.maximumHeight + 2 * Self.margin)
        let window = KeyPanel(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.onKey = { [weak self] in self?.handle($0) ?? false }
        window.level = .modalPanel
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false  // the glass draws its own; the window's would be square
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        window.delegate = self

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 24)
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self
        field.setAccessibilityLabel("Search")
        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        searchIcon.symbolConfiguration = .init(pointSize: 20, weight: .medium)
        completion.font = field.font
        completion.textColor = .tertiaryLabelColor
        completion.lineBreakMode = .byTruncatingTail
        completion.setAccessibilityElement(false)
        searchIcon.contentTintColor = .secondaryLabelColor
        filter.bezelStyle = .accessoryBarAction
        filter.target = self
        filter.action = #selector(showFilter)
        filter.refusesFirstResponder = true
        filter.isHidden = true
        message.font = .systemFont(ofSize: 14)
        message.textColor = .secondaryLabelColor
        message.alignment = .center

        let column = NSTableColumn(identifier: .init("item"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = .zero
        table.style = .plain
        table.backgroundColor = .clear
        table.refusesFirstResponder = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.doubleAction = #selector(doubleClicked)
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false
        for view in [searchIcon, chip, completion, field, topIcon, filter] { barContent.addSubview(view) }
        for view in [scroll, preview, message, hints] { resultsContent.addSubview(view) }
        for (glass, inside, radius) in [(bar, barContent, Self.barHeight / 2), (results, resultsContent, 26)] {
            glass.cornerRadius = radius
            // Dark or light enough that text behind doesn't compete.
            glass.tintColor = .windowBackgroundColor.withAlphaComponent(0.55)
            glass.contentView = inside
            content.addSubview(glass)
        }
        window.contentView = content
        return window
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Borderless windows normally can't be typed into.
private final class KeyPanel: NSPanel {
    var onKey: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey?(event) == true { return }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if onKey?(event) == true { return true }
        // Perch has no Edit menu to provide these.
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let action: Selector? = switch (flags, event.charactersIgnoringModifiers?.lowercased()) {
        case (.command, "a"): #selector(NSText.selectAll)
        case (.command, "c"): #selector(NSText.copy(_:))
        case (.command, "v"): #selector(NSText.paste)
        case (.command, "x"): #selector(NSText.cut)
        case (.command, "z"): Selector(("undo:"))
        default: nil
        }
        if let action, NSApp.sendAction(action, to: nil, from: self) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

private final class LauncherRow: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 16, yRadius: 16).fill()
    }

    // Keeps text in its normal color.
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}

/// A section's name, and the shortcut to the tab with more of it.
private final class LauncherHeading: NSView {
    private let title = NSTextField(labelWithString: "")
    private let more = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        title.font = .systemFont(ofSize: 11, weight: .semibold)
        more.font = .systemFont(ofSize: 11)
        for view in [title, more] {
            view.textColor = .secondaryLabelColor
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            title.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            more.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            more.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ section: LauncherSection) {
        title.stringValue = section.title
        more.stringValue = section.page.map { "Show All  \($0.shortcut)" } ?? ""
    }
}

private final class LauncherCell: NSView {
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let subtitle = NSTextField(labelWithString: "")
    private let shortcut = NSTextField(labelWithString: "")
    private let hints = KeyHints()
    private var hasHints = false

    var isChosen = false {
        didSet {
            hints.isHidden = !(isChosen && hasHints)
            shortcut.isHidden = shortcut.stringValue.isEmpty || !hints.isHidden
        }
    }

    init() {
        super.init(frame: .zero)
        title.font = .systemFont(ofSize: 14, weight: .medium)
        subtitle.font = .systemFont(ofSize: 12)
        subtitle.textColor = .secondaryLabelColor
        shortcut.font = .systemFont(ofSize: 13)
        shortcut.textColor = .tertiaryLabelColor
        icon.contentTintColor = .labelColor
        icon.symbolConfiguration = .init(pointSize: 18, weight: .regular)

        let text = NSStackView(views: [title, subtitle])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        let row = NSStackView(views: [icon, text, shortcut, hints])
        row.distribution = .fill
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        for label in [title, subtitle] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        text.setHuggingPriority(.defaultLow, for: .horizontal)
        text.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for view in [shortcut, hints] as [NSView] { view.setContentHuggingPriority(.required, for: .horizontal) }
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: LauncherIcon.size),
            icon.heightAnchor.constraint(equalToConstant: LauncherIcon.size),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ item: LauncherItem, hasHints: Bool) {
        title.stringValue = item.title
        subtitle.stringValue = item.subtitle
        subtitle.isHidden = item.subtitle.isEmpty
        shortcut.stringValue = item.shortcut
        // A row that shows its own shortcut doesn't need the usual ones.
        self.hasHints = hasHints && item.shortcut.isEmpty
        if self.hasHints { hints.show(item) }
        LauncherIcon.show(item.icon, in: icon)
    }
}

/// What Return does, and ⌘K when there's more.
private final class KeyHints: NSStackView {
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

private final class KeyCap: NSView {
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
private final class PageChip: NSView {
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")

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
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
    }
}

@MainActor
private enum LauncherIcon {
    static let size: CGFloat = 32

    static func show(_ icon: LauncherItem.Icon, in view: NSImageView) {
        view.toolTip = nil
        switch icon {
        case .file(let path): view.image = file(path)
        case .symbol(let name): view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        case .color(let color):
            view.image = NSImage(size: NSSize(width: 24, height: 24), flipped: false) { rect in
                color.setFill()
                NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill()
                return true
            }
        case .image(let path):
            let placeholder = NSImage(systemSymbolName: "photo", accessibilityDescription: nil)
            view.image = placeholder
            Task { [weak view] in
                let small = await Thumbnails.image(at: path, size: Int(size) * 2)
                // The row may show something else by now.
                if let small, let view, view.image === placeholder { view.image = small }
            }
        }
    }

    /// Just the size shown. The icons macOS hands out include far larger versions.
    private static func file(_ path: String) -> NSImage? {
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
