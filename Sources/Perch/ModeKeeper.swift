import AppKit
import DisplayKit

/// Remembers the mode chosen for each display and puts it back if something else changes it.
@MainActor
final class ModeKeeper {
    private let defaults = UserDefaults.standard
    private var check: Task<Void, Never>?
    private var recentRestores: [Date] = []
    /// True while the user is trying out a mode.
    var isPaused = false

    var isEnabled: Bool {
        get { defaults.object(forKey: "keepMode") as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: "keepMode")
            // Keep what's on screen now, not an older choice.
            if newValue {
                for display in Display.online() {
                    if let mode = display.currentMode { remember(mode, for: display) }
                }
            }
        }
    }

    func start() {
        // On first run, adopt a sharp mode that's already set up.
        for display in Display.online() where savedMode(for: display) == nil {
            if let mode = display.currentMode, mode.isHiDPI { remember(mode, for: display) }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleCheck() }
        }
        scheduleCheck()
    }

    func remember(_ mode: DisplayMode, for display: Display) {
        guard let key = key(for: display), let data = try? JSONEncoder().encode(mode) else { return }
        defaults.set(data, forKey: key)
    }

    private func savedMode(for display: Display) -> DisplayMode? {
        key(for: display).flatMap(defaults.data(forKey:))
            .flatMap { try? JSONDecoder().decode(DisplayMode.self, from: $0) }
    }

    private func key(for display: Display) -> String? { display.uuid.map { "mode.\($0)" } }

    private func scheduleCheck() {
        check?.cancel()
        check = Task { [weak self] in
            // macOS sends several changes in a row; wait until they settle.
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.restore() }
        }
    }

    private func restore() {
        guard isEnabled, !isPaused else { return }
        for display in Display.online() {
            guard let saved = savedMode(for: display), let current = display.currentMode,
                  !current.looksSame(as: saved),
                  let target = display.modes.selectable.first(where: { $0.looksSame(as: saved) }) else { continue }
            // Give up rather than fight another app forever.
            recentRestores.removeAll { $0.timeIntervalSinceNow < -30 }
            guard recentRestores.count < 3 else { return }
            recentRestores.append(Date())
            try? display.apply(target, .permanent)
        }
    }
}
