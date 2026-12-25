import CoreGraphics
import DisplayKit
import Foundation

/// Brightness, volume, color and the like of every monitor, shared by the menu and the keyboard.
@MainActor
final class MonitorLevels {
    private struct Key: Hashable {
        let display: Display
        let setting: MonitorControl.Setting
    }

    private var controls: [Display: MonitorControl] = [:]
    private var known: [Key: (level: MonitorControl.Level, date: Date)] = [:]
    private var waitingSteps: [Key: Int] = [:]
    private var knownChoices: [Display: MonitorChoices] = [:]

    func level(_ setting: MonitorControl.Setting, of display: Display) -> MonitorControl.Level? {
        known[Key(display: display, setting: setting)]?.level
    }

    /// Asks the monitor, since its own buttons may have changed the value.
    @discardableResult
    func refresh(_ setting: MonitorControl.Setting, of display: Display) async -> MonitorControl.Level? {
        let key = Key(display: display, setting: setting), start = Date()
        guard let level = await control(display).read(setting), level.maximum > 0 else { return nil }
        // Something newer was set while the monitor was answering.
        if let (newer, date) = known[key], date > start { return newer }
        known[key] = (level, Date())
        return level
    }

    func set(_ setting: MonitorControl.Setting, of display: Display, to fraction: Double) {
        let maximum = level(setting, of: display)?.maximum ?? 100
        store(.init(value: Int((fraction * Double(maximum)).rounded()), maximum: maximum), setting, display)
    }

    /// For settings that are a list rather than a scale.
    func set(_ setting: MonitorControl.Setting, of display: Display, toValue value: Int) {
        store(.init(value: value, maximum: level(setting, of: display)?.maximum ?? 255), setting, display)
    }

    /// Named looks the monitor offers. Empty until it has answered.
    func pictureModes(of display: Display) -> [PictureMode] {
        PictureMode.available(knownChoices[display]?.pictureModes ?? [], vendor: CGDisplayVendorNumber(display.id))
    }

    /// The monitor is only asked once, since this never changes and takes a second.
    func choices(of display: Display) async -> MonitorChoices? {
        if let choices = knownChoices[display] { return choices }
        let choices = await control(display).readChoices()
        knownChoices[display] = choices
        return choices
    }

    /// Forgets monitors that were unplugged, since macOS may give their number to another.
    func forgetAll(except displays: [Display]) {
        let displays = Set(displays)
        controls = controls.filter { displays.contains($0.key) }
        knownChoices = knownChoices.filter { displays.contains($0.key) }
        known = known.filter { displays.contains($0.key.display) }
    }

    // MARK: Warmth

    /// From -1 (cool) to 1 (warm). Nil when the monitor or its picture mode doesn't allow changing it.
    func warmth(of display: Display) -> Double? {
        guard knownChoices[display]?.colorPresets.contains(Warmth.customPreset) == true,
              let preset = level(.colorPreset, of: display), let red = level(.red, of: display),
              level(.green, of: display) != nil, let blue = level(.blue, of: display) else { return nil }
        if preset.value == Warmth.customPreset { return Warmth.value(red: red.fraction, blue: blue.fraction) }
        return Warmth.value(preset: preset.value)
    }

    func refreshWarmth(of display: Display) async -> Double? {
        guard await choices(of: display)?.colorPresets.contains(Warmth.customPreset) == true else { return nil }
        for setting in [MonitorControl.Setting.colorPreset, .red, .green, .blue] { await refresh(setting, of: display) }
        return warmth(of: display)
    }

    func setWarmth(of display: Display, to warmth: Double) {
        let hasNeutral = knownChoices[display]?.colorPresets.contains(Warmth.neutralPreset) == true
        let isNeutral = warmth == 0 && hasNeutral
        // Monitors ignore the colors unless the custom preset is on, so it goes first and neutral goes last.
        if !isNeutral { usePreset(Warmth.customPreset, of: display) }
        let colors = Warmth.colors(for: warmth)
        set(.red, of: display, to: colors.red)
        set(.green, of: display, to: colors.green)
        set(.blue, of: display, to: colors.blue)
        if isNeutral { usePreset(Warmth.neutralPreset, of: display) }
    }

    private func usePreset(_ preset: Int, of display: Display) {
        if level(.colorPreset, of: display)?.value != preset { set(.colorPreset, of: display, toValue: preset) }
    }

    /// Moves by 5% steps, then reports the new level.
    func step(_ setting: MonitorControl.Setting, of display: Display, by steps: Int,
              then report: @escaping (MonitorControl.Level) -> Void) {
        let key = Key(display: display, setting: setting)
        if let (level, date) = known[key], date.timeIntervalSinceNow > -5 {
            let new = level.stepped(by: steps)
            store(new, setting, display)
            report(new)
            return
        }
        // Not sure of the value: ask first, and add up presses made meanwhile.
        let isAsking = waitingSteps[key] != nil
        waitingSteps[key, default: 0] += steps
        guard !isAsking else { return }
        Task {
            let level = await refresh(setting, of: display)
            let steps = waitingSteps.removeValue(forKey: key) ?? 0
            guard let new = level?.stepped(by: steps) else { return }
            store(new, setting, display)
            report(new)
        }
    }

    private func store(_ level: MonitorControl.Level, _ setting: MonitorControl.Setting, _ display: Display) {
        known[Key(display: display, setting: setting)] = (level, Date())
        control(display).write(setting, value: level.value)
    }

    private func control(_ display: Display) -> MonitorControl {
        if let control = controls[display] { return control }
        let control = MonitorControl(display: display)
        controls[display] = control
        return control
    }
}
