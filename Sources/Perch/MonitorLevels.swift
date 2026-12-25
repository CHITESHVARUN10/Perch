import DisplayKit
import Foundation

/// Brightness, contrast and volume of every monitor, shared by the menu and the keyboard.
@MainActor
final class MonitorLevels {
    private struct Key: Hashable {
        let display: Display
        let setting: MonitorControl.Setting
    }

    private var controls: [Display: MonitorControl] = [:]
    private var known: [Key: (level: MonitorControl.Level, date: Date)] = [:]
    private var waitingSteps: [Key: Int] = [:]

    func level(_ setting: MonitorControl.Setting, of display: Display) -> MonitorControl.Level? {
        known[Key(display: display, setting: setting)]?.level
    }

    /// Asks the monitor, since its own buttons may have changed the value.
    @discardableResult
    func refresh(_ setting: MonitorControl.Setting, of display: Display) async -> MonitorControl.Level? {
        guard let level = await control(display).read(setting), level.maximum > 0 else { return nil }
        known[Key(display: display, setting: setting)] = (level, Date())
        return level
    }

    func set(_ setting: MonitorControl.Setting, of display: Display, to fraction: Double) {
        let maximum = level(setting, of: display)?.maximum ?? 100
        store(.init(value: Int((fraction * Double(maximum)).rounded()), maximum: maximum), setting, display)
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
