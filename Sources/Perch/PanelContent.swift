import AppKit
import DisplayKit
import ServiceManagement

/// What the control panel shows. Built each time it opens, so nothing has to watch displays in the background.
extension AppDelegate {
    @objc func togglePanel() {
        if panel.isOpen { return panel.close() }
        guard !panel.justClosed, let button = statusItem?.button else { return }
        keyboard.startMediaKeys()
        windows.update()
        panel.open(cards(), below: button)
    }

    private func rebuildPanel() {
        if panel.isOpen { panel.replace(cards()) }
    }

    /// Closes the panel first, for actions that show something else.
    private func closing(_ action: @escaping @MainActor () -> Void) -> @MainActor (NSView) -> Void {
        { [weak self] _ in
            self?.panel.close()
            action()
        }
    }

    private func cards() -> [NSView] {
        updatePanelVolume = {}
        let displays = Display.online()
        levels.forgetAll(except: displays)
        var cards: [NSView] = []
        if !AXIsProcessTrusted() { cards.append(permissionCard()) }
        cards += displays.map(displayCard)
        if let output = AudioOutput.current { cards.append(soundCard(output)) }
        return cards + [toolsCard(), footer()]
    }

    private func permissionCard() -> NSView {
        let text = NSTextField(wrappingLabelWithString:
            "Click + below the list and choose Perch. Without this, macOS hides the knob and other apps' windows from Perch.")
        text.font = .systemFont(ofSize: 12)
        text.textColor = .secondaryLabelColor
        text.preferredMaxLayoutWidth = 300
        let allow = Tile("Allow Volume Knob and Snapping", detail: "Opens System Settings", symbol: "dial.medium", isOn: true,
                         handler: closing { [keyboard] in keyboard.requestPermission() })
        return Card([allow, text])
    }

    // MARK: Display

    private func displayCard(_ display: Display) -> NSView {
        let color = NSStackView(views: [
            warmth(on: display), level(.sharpness, title: "Sharpness", symbol: "triangle", on: display),
        ])
        color.distribution = .fillEqually
        color.spacing = 12
        var rows: [NSView] = [
            level(.brightness, title: "Brightness", symbol: "sun.max.fill", on: display),
            level(.contrast, title: "Contrast", symbol: "circle.lefthalf.filled", on: display),
            color, pictureMode(on: display),
        ]
        guard let current = display.currentMode else { return Card([CardHeader(name(of: display))] + rows) }
        let modes = display.modes
        if let row = resolutionSlider(display, current: current, stops: modes.sliderStops(for: current)) { rows.append(row) }

        let other = modes.counterpart(of: current, hiDPI: !current.isHiDPI)
        let hiDPI = Tile("HiDPI", detail: other == nil ? "Fixed at this size" : current.isHiDPI ? "On, sharp text" : "Off",
                         symbol: "sparkles", isOn: current.isHiDPI) { [weak self] _ in
            guard let self, let other else { return NSSound.beep() }
            panel.close()
            switchNow(display, to: other)
        }
        let rate = Tile("Refresh Rate", detail: "\(current.hertz) Hz", symbol: "gauge.with.dots.needle.67percent",
                        opensMenu: true) { [weak self] view in
            self?.modeMenu(modes.refreshRates(for: current), display: display, current: current) { "\($0.hertz) Hz" }
                .dropDown(from: view)
        }
        rows.append(Tile.pair(hiDPI, rate))
        let all = TextButton("All Modes", opensMenu: true) { [weak self] view in
            self?.modeMenu(modes.selectable, display: display, current: current) {
                "\($0.sizeLabel), \($0.hertz) Hz" + ($0.isHiDPI ? ", HiDPI" : "")
            }.dropDown(from: view)
        }
        return Card([CardHeader(name(of: display), button: all)] + rows)
    }

    private func level(_ setting: MonitorControl.Setting, title: String, symbol: String, on display: Display) -> NSView {
        let known = levels.level(setting, of: display)
        // Sharpness often has only a few steps.
        let stops = known.map { $0.maximum <= 20 ? $0.maximum + 1 : 0 } ?? 0
        let row = SliderRow(title: title, symbol: symbol, value: known?.fraction ?? 0, stops: stops, format: Self.percent) {
            [levels] fraction, _ in levels.set(setting, of: display, to: fraction)
        }
        row.isHidden = known == nil  // shown once the monitor answers
        Task {
            guard let level = await levels.refresh(setting, of: display) else { return }
            row.show(level.fraction)
            guard row.isHidden else { return }
            row.isHidden = false
            panel.fit()
        }
        return row
    }

    private func warmth(on display: Display) -> NSView {
        let known = levels.warmth(of: display)
        let row = SliderRow(title: "Color", symbol: "thermometer.medium", range: -1...1, value: known ?? 0, isWarmth: true, format: {
            let percent = Self.percent(abs($0))
            return percent == "0%" ? "Neutral" : ($0 > 0 ? "Warm " : "Cool ") + percent
        }) { [levels] value, _ in levels.setWarmth(of: display, to: value) }
        row.isHidden = known == nil
        Task {
            let value = await levels.refreshWarmth(of: display)
            if let value { row.show(value) }
            guard row.isHidden != (value == nil) else { return }
            row.isHidden = value == nil
            panel.fit()
        }
        return row
    }

    private func pictureMode(on display: Display) -> NSView {
        func current() -> String {
            let value = levels.level(.pictureMode, of: display)?.value
            return levels.pictureModes(of: display).first { $0.value == value }?.name ?? "Choose"
        }
        let tile = Tile("Picture Mode", detail: current(), symbol: "photo", opensMenu: true) { [weak self] view in
            guard let self else { return }
            let menu = NSMenu()
            for mode in levels.pictureModes(of: display) {
                let item = ActionItem(mode.name) { [weak self] in
                    guard let self else { return }
                    levels.set(.pictureMode, of: display, toValue: mode.value)
                    (view as? Tile)?.show(mode.name)
                    // Each mode has its own brightness, color and sharpness, which take a moment to change.
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        self.rebuildPanel()
                    }
                }
                item.state = mode.value == levels.level(.pictureMode, of: display)?.value ? .on : .off
                menu.addItem(item)
            }
            menu.dropDown(from: view)
        }
        func isMissing() -> Bool {
            levels.pictureModes(of: display).isEmpty || levels.level(.pictureMode, of: display) == nil
        }
        tile.isHidden = isMissing()
        Task {
            _ = await levels.choices(of: display)
            await levels.refresh(.pictureMode, of: display)
            tile.show(current())
            guard tile.isHidden != isMissing() else { return }
            tile.isHidden = isMissing()
            panel.fit()
        }
        return tile
    }

    private func resolutionSlider(_ display: Display, current: DisplayMode, stops: [DisplayMode]) -> NSView? {
        guard stops.count > 1, let index = stops.firstIndex(where: { $0.hasSameSize(as: current) }) else { return nil }
        func stop(_ value: Double) -> DisplayMode { stops[min(max(Int(value.rounded()), 0), stops.count - 1)] }
        return SliderRow(title: "Resolution", symbol: "arrow.up.left.and.arrow.down.right",
                         range: 0...Double(stops.count - 1), value: Double(index), stops: stops.count,
                         format: { stop($0).sizeLabel }) { [weak self] value, isFinal in
            // Switch on release; changing at every stop would flash the screen.
            guard isFinal, !stop(value).hasSameSize(as: current) else { return }
            self?.panel.close()
            self?.switchNow(display, to: stop(value))
        }
    }

    private func modeMenu(_ modes: [DisplayMode], display: Display, current: DisplayMode,
                          label: (DisplayMode) -> String) -> NSMenu {
        let menu = NSMenu()
        for mode in modes {
            let item = ActionItem(label(mode)) { [weak self] in
                self?.panel.close()
                self?.tryOut(display, from: current, to: mode)
            }
            item.state = mode.looksSame(as: current) ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    // MARK: Sound

    /// A Multi-Output Device gets one slider for everything and one per speaker.
    private func soundCard(_ output: AudioOutput) -> NSView {
        let speakers = mixer.speakers(of: output)
        // The slider being dragged ignores this, so moving one can simply update them all.
        let update: () -> Void = { [weak self] in self?.updatePanelVolume() }
        var rows = speakers.map { speaker in
            SliderRow(title: speaker.name, symbol: "speaker.wave.2.fill", value: mixer.volume(of: speaker) ?? 0,
                      format: Self.percent) { [mixer] value, _ in
                mixer.setVolume(of: speaker, to: value)
                update()
            }
        }
        var show = zip(rows, speakers).map { row, speaker in
            { [mixer, weak row] in row?.show(mixer.volume(of: speaker) ?? 0) ?? () }
        }
        if speakers.count > 1 {
            let master = SliderRow(title: "All Speakers", symbol: "hifispeaker.2.fill", value: mixer.master(of: speakers),
                                   format: Self.percent) { [mixer] value, _ in
                mixer.setMaster(of: speakers, to: value)
                update()
            }
            rows.insert(master, at: 0)
            show.append { [mixer, weak master] in master?.show(mixer.master(of: speakers)) ?? () }
        }
        // Holds the sliders weakly: they already hold this, and would otherwise never be freed.
        updatePanelVolume = { [show] in show.forEach { $0() } }
        Task {
            await mixer.refresh(speakers)
            update()
        }

        let choose = TextButton(output.name, opensMenu: true) { [weak self] view in
            let menu = NSMenu()
            for choice in AudioOutput.all {
                let item = ActionItem(choice.name) {
                    choice.makeCurrent()
                    // macOS takes a moment to switch.
                    Task {
                        try? await Task.sleep(for: .milliseconds(300))
                        self?.rebuildPanel()
                    }
                }
                item.state = choice == output ? .on : .off
                menu.addItem(item)
            }
            menu.dropDown(from: view)
        }
        return Card([CardHeader("Sound", button: choose)] + rows)
    }

    // MARK: Tools

    private func toolsCard() -> NSView {
        let open = Tile("Launcher", detail: "⌥ Space", symbol: "magnifyingglass", handler: closing { [launcher] in launcher.toggle() })
        let history = Tile("Clipboard", detail: "⌥ V", symbol: "doc.on.clipboard",
                           handler: closing { [launcher] in launcher.toggleClipboard() })
        let snapping = windows.menu()
        let snap: Tile
        if let snapping {
            snap = Tile("Snap Window", detail: "⌃⌥ and arrows", symbol: "rectangle.split.2x1", opensMenu: true) { view in
                snapping.dropDown(from: view)
            }
        } else {
            snap = Tile("Snap with Perch", detail: "Quits Rectangle", symbol: "rectangle.split.2x1") { [weak self] _ in
                self?.windows.quitRectangle()
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    self?.rebuildPanel()
                }
            }
        }
        let keep = Tile("Keep Resolution", detail: keeper.isEnabled ? "On" : "Off", symbol: "lock.display",
                        isOn: keeper.isEnabled) { [weak self] _ in
            self?.keeper.isEnabled.toggle()
            self?.rebuildPanel()
        }
        keep.toolTip = "Puts your resolution and HiDPI back if something else changes them."
        let card = Card([Tile.pair(open, history), Tile.pair(snap, keep)])
        return card
    }

    private func footer() -> NSView {
        let settings = TextButton("Settings", symbol: "gearshape") { [weak self] view in
            self?.settingsMenu().dropDown(from: view)
        }
        let quit = TextButton("Quit", symbol: "power") { _ in NSApp.terminate(nil) }
        let row = NSStackView()
        row.addView(settings, in: .leading)
        row.addView(quit, in: .trailing)
        row.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 2, right: 8)
        return row
    }

    private func settingsMenu() -> NSMenu {
        let clipboard = launcher.clipboard
        let login = ActionItem("Launch at Login") { [weak self] in self?.toggleLaunchAtLogin() }
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        let keep = ActionItem("Keep Clipboard History") { clipboard.isEnabled.toggle() }
        keep.state = clipboard.isEnabled ? .on : .off
        let menu = NSMenu()
        menu.items = [login, .separator(), keep, ActionItem("Clear Clipboard Except Pinned") { clipboard.clear() }]
        return menu
    }

    private static func percent(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))%" }
}

@MainActor
private extension NSMenu {
    func dropDown(from view: NSView) {
        let y = view.isFlipped ? view.bounds.maxY + 4 : view.bounds.minY - 4
        popUp(positioning: nil, at: NSPoint(x: view.bounds.minX, y: y), in: view)
    }
}
