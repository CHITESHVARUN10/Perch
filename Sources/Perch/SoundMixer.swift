import DisplayKit
import Foundation
import LauncherKit

/// Volume of whatever is playing, including each speaker of a Multi-Output Device.
@MainActor
final class SoundMixer {
    struct Speaker {
        fileprivate enum Control { case system(AudioOutput), monitor(Display) }
        let name: String
        fileprivate let control: Control
    }

    private let levels: MonitorLevels
    private let monitor: (AudioOutput) -> Display?
    /// Remembers the balance, even while everything is at zero.
    private var mix = VolumeMix(levels: [])
    private var mixedSpeakers: [String] = []
    private var beforeMute: Double?
    private var waitingSteps = 0
    private var isStepping = false
    private var lastStep = Date.distantPast

    /// `monitor` finds the display that a monitor's speakers belong to.
    init(levels: MonitorLevels, monitor: @escaping (AudioOutput) -> Display?) {
        self.levels = levels
        self.monitor = monitor
    }

    /// Speakers whose volume can be set. Several for a Multi-Output Device.
    func speakers(of output: AudioOutput) -> [Speaker] {
        let members = output.members
        return (members.isEmpty ? [output] : members).compactMap { output in
            if output.hasSystemVolume { return Speaker(name: output.name, control: .system(output)) }
            return monitor(output).map { Speaker(name: output.name, control: .monitor($0)) }
        }
    }

    /// Nil until a monitor has answered once.
    func volume(of speaker: Speaker) -> Double? {
        switch speaker.control {
        case .system(let output): output.systemVolume
        case .monitor(let display): levels.level(.volume, of: display)?.fraction
        }
    }

    func setVolume(of speaker: Speaker, to value: Double) {
        switch speaker.control {
        case .system(let output): output.setSystemVolume(value)
        case .monitor(let display): levels.set(.volume, of: display, to: value)
        }
    }

    /// Asks monitors for their volume, since their own buttons may have changed it.
    func refresh(_ speakers: [Speaker]) async {
        for case .monitor(let display) in speakers.map(\.control) { await levels.refresh(.volume, of: display) }
    }

    func master(of speakers: [Speaker]) -> Double {
        sync(speakers)
        return mix.master
    }

    /// Moves all speakers together and keeps their balance.
    func setMaster(of speakers: [Speaker], to value: Double) {
        sync(speakers)
        mix.setMaster(value)
        for (speaker, level) in zip(speakers, mix.levels) { setVolume(of: speaker, to: level) }
    }

    private func sync(_ speakers: [Speaker]) {
        let names = speakers.map(\.name), current = speakers.map { volume(of: $0) ?? 0 }
        if names == mixedSpeakers { return mix.update(to: current) }
        mixedSpeakers = names
        mix = VolumeMix(levels: current)
        beforeMute = nil
    }

    // MARK: Keys

    func step(_ speakers: [Speaker], by steps: Int, then report: @escaping (Double) -> Void) {
        waitingSteps += steps
        guard !isStepping else { return }  // the running step picks these up
        isStepping = true
        Task {
            // Asking a monitor is slow, so while a knob is turning trust the last value.
            if lastStep.timeIntervalSinceNow < -3 { await refresh(speakers) }
            lastStep = Date()
            isStepping = false
            let level = MonitorControl.Level(value: Int((master(of: speakers) * 100).rounded()), maximum: 100)
            let new = level.stepped(by: waitingSteps).fraction
            waitingSteps = 0
            setMaster(of: speakers, to: new)
            report(new)
        }
    }

    func toggleMute(_ speakers: [Speaker], then report: @escaping (Double) -> Void) {
        Task {
            await refresh(speakers)
            let master = master(of: speakers)
            let new = master > 0 ? 0 : beforeMute ?? 0.25
            beforeMute = master > 0 ? master : nil
            setMaster(of: speakers, to: new)
            report(new)
        }
    }
}
