import AppKit
import DisplayKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem?
    let keeper = ModeKeeper()
    let levels = MonitorLevels()
    lazy var mixer = SoundMixer(levels: levels) { [weak self] in self?.monitor(for: $0) }
    lazy var popup = LevelPopup()
    let panel = ControlPanel()
    /// Moves the open panel's volume sliders to where the speakers are now.
    var updatePanelVolume: () -> Void = {}
    let hotKeys = HotKeys()
    lazy var windows = WindowShortcuts(hotKeys: hotKeys) { [keyboard] in keyboard.requestPermission() }
    lazy var launcher = Launcher(commands: windows.commands)
    lazy var keyboard = KeyboardControls { [weak self] in self?.press($0) ?? false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "bird.fill", accessibilityDescription: "Perch")
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.window?.colorSpace = .sRGB  // each color format costs macOS 1.6 MB of tables
        statusItem = item
        panel.onClose = { [weak self] in
            self?.updatePanelVolume = {}
            Memory.giveBackSoon()
        }
        keeper.start()
        keyboard.startFunctionKeys(hotKeys)
        windows.start()
        launcher.start(hotKeys)
        keyboard.start()
        // Ask early so sliders are ready the first time the panel opens.
        Task {
            for display in Display.online() {
                for setting in [MonitorControl.Setting.brightness, .contrast, .volume, .sharpness, .pictureMode] {
                    await levels.refresh(setting, of: display)
                }
                _ = await levels.refreshWarmth(of: display)
            }
            Memory.giveBackSoon()
        }
    }

    func applicationWillTerminate(_ notification: Notification) { launcher.clipboard.saveNow() }

    private func screen(of display: Display) -> NSScreen? {
        NSScreen.screens.first {
            $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == display.id
        }
    }

    func name(of display: Display) -> String {
        screen(of: display)?.localizedName ?? "Display \(display.id)"
    }

    /// The monitor whose speakers are playing, if any.
    private func monitor(for output: AudioOutput) -> Display? {
        guard output.isMonitor else { return nil }
        let displays = Display.online()
        return displays.first { name(of: $0) == output.name } ?? (displays.count == 1 ? displays[0] : nil)
    }

    // MARK: Keyboard

    /// Returns false when macOS should handle the key itself.
    private func press(_ key: KeyboardControls.Key) -> Bool {
        switch key {
        case .brightnessDown, .brightnessUp:
            guard let display = displayUnderPointer() else { return false }
            levels.step(.brightness, of: display, by: key == .brightnessUp ? 1 : -1) { [weak self] level in
                guard let self else { return }
                showPopup(name(of: display), level.fraction,
                          symbol: level.fraction < 0.5 ? "sun.min.fill" : "sun.max.fill", on: display)
            }
        case .volumeDown, .volumeUp, .mute:
            // macOS already does this well for speakers it can control.
            guard let output = AudioOutput.current, !output.hasSystemVolume else { return false }
            let speakers = mixer.speakers(of: output)
            guard !speakers.isEmpty else { return false }
            let name = speakers.count > 1 ? "All Speakers" : speakers[0].name
            let report: (Double) -> Void = { [weak self] volume in
                guard let self else { return }
                if panel.isOpen { return updatePanelVolume() }
                showPopup(name, volume, symbol: Self.speakerSymbol(volume), on: displayUnderPointer())
            }
            if key == .mute {
                mixer.toggleMute(speakers, then: report)
            } else {
                mixer.step(speakers, by: key == .volumeUp ? 1 : -1, then: report)
            }
        }
        return true
    }

    private static func speakerSymbol(_ fraction: Double) -> String {
        switch fraction {
        case ...0: "speaker.slash.fill"
        case ..<0.34: "speaker.wave.1.fill"
        case ..<0.67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }

    private func displayUnderPointer() -> Display? {
        let displays = Display.online()
        return displays.first { screen(of: $0)?.frame.contains(NSEvent.mouseLocation) == true } ?? displays.first
    }

    private func showPopup(_ title: String, _ fraction: Double, symbol: String, on display: Display?) {
        popup.show(title, symbol: symbol, fraction: fraction, on: display.flatMap(screen),
                   below: statusItem?.button?.window?.frame)
    }

    /// For the HiDPI switch and resolution slider, which only offer modes macOS marks as safe.
    func switchNow(_ display: Display, to mode: DisplayMode) {
        do {
            try display.apply(mode, .permanent)
            keeper.remember(mode, for: display)
        } catch {
            show(error)
        }
    }

    /// Temporary until confirmed, so an unusable picture always undoes itself.
    func tryOut(_ display: Display, from old: DisplayMode, to new: DisplayMode) {
        guard !new.looksSame(as: old) else { return }
        keeper.isPaused = true
        defer { keeper.isPaused = false }
        do {
            try display.apply(new, .untilAppExits)
            if confirmChange(to: new) {
                try display.apply(new, .permanent)
                keeper.remember(new, for: display)
            } else {
                try display.apply(old, .untilAppExits)
            }
        } catch {
            show(error)
        }
    }

    private func confirmChange(to mode: DisplayMode) -> Bool {
        var remaining = 15
        let alert = NSAlert()
        alert.messageText = "Keep \(mode.sizeLabel) at \(mode.hertz) Hz?"
        alert.informativeText = "Reverting in \(remaining) seconds."
        // Return reverts, so a blind key press is safe.
        alert.addButton(withTitle: "Revert")
        alert.addButton(withTitle: "Keep")
        let timer = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                remaining -= 1
                alert.informativeText = "Reverting in \(remaining) seconds."
                if remaining <= 0 { NSApp.abortModal() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        defer { timer.invalidate() }
        NSApp.activate()
        return alert.runModal() == .alertSecondButtonReturn
    }

    func toggleLaunchAtLogin() {
        do {
            let service = SMAppService.mainApp
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            show(error)
        }
    }

    private func show(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "That didn't work"
        alert.informativeText = (error as? DisplayError)?.description ?? error.localizedDescription
        NSApp.activate()
        alert.runModal()
    }
}

@MainActor
enum Memory {
    private static var task: Task<Void, Never>?

    /// Windows leave a lot of freed memory behind that macOS would otherwise count as Perch's.
    static func giveBackSoon() {
        task?.cancel()
        task = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { malloc_zone_pressure_relief(nil, 0) }
        }
    }
}

/// Menu item that runs a closure.
final class ActionItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(_ title: String, handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc @MainActor private func run() { handler() }
}
