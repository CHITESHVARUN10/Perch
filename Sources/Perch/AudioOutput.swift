import AudioToolbox

/// The speakers macOS is currently playing through.
struct AudioOutput: Hashable {
    private let id: AudioObjectID

    static var current: AudioOutput? {
        var id = AudioObjectID(kAudioObjectUnknown)
        guard read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, into: &id),
              id != kAudioObjectUnknown else { return nil }
        return AudioOutput(id: id)
    }

    /// Everything that can play sound, by name.
    static var all: [AudioOutput] {
        devices.filter(\.canPlay).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static var devices: [AudioOutput] {
        var address = address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.map(AudioOutput.init)
    }

    private var canPlay: Bool {
        var address = Self.address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private var uid: String {
        var uid: Unmanaged<CFString>?
        guard Self.read(id, kAudioDevicePropertyDeviceUID, into: &uid), let uid else { return "" }
        return uid.takeRetainedValue() as String
    }

    /// The connected speakers inside a Multi-Output Device. Empty for ordinary outputs.
    var members: [AudioOutput] {
        var list: Unmanaged<CFArray>?
        guard Self.read(id, kAudioAggregateDevicePropertyFullSubDeviceList, into: &list),
              let ids = list?.takeRetainedValue() as? [String] else { return [] }
        let devices = Self.devices
        return ids.compactMap { id in devices.first { $0.uid == id && $0.canPlay } }
    }

    func makeCurrent() {
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        var id = id
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                   UInt32(MemoryLayout<AudioObjectID>.size), &id)
    }

    var name: String {
        var name: Unmanaged<CFString>?
        guard Self.read(id, kAudioObjectPropertyName, into: &name), let name else { return "Speakers" }
        return name.takeRetainedValue() as String
    }

    /// False for most monitors, whose volume has to be set over the display cable.
    var hasSystemVolume: Bool {
        var address = Self.address(Self.volume, kAudioDevicePropertyScopeOutput)
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(id, &address)
            && AudioObjectIsPropertySettable(id, &address, &settable) == noErr && settable.boolValue
    }

    /// True for speakers in a monitor.
    var isMonitor: Bool {
        var transport: UInt32 = 0
        guard Self.read(id, kAudioDevicePropertyTransportType, into: &transport) else { return false }
        return [kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort].contains(transport)
    }

    var systemVolume: Double {
        var value: Float32 = 0
        _ = Self.read(id, Self.volume, kAudioDevicePropertyScopeOutput, into: &value)
        return Double(value)
    }

    func setSystemVolume(_ value: Double) {
        write(Self.volume, Float32(value))
        write(kAudioDevicePropertyMute, UInt32(0))  // moving the slider should always be heard
    }

    private static let volume = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                                into value: inout T) -> Bool {
        var address = address(selector, scope)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) == noErr
        }
    }

    private func write<T>(_ selector: AudioObjectPropertySelector, _ value: T) {
        var address = Self.address(selector, kAudioDevicePropertyScopeOutput)
        guard AudioObjectHasProperty(id, &address) else { return }
        withUnsafePointer(to: value) {
            _ = AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<T>.size), $0)
        }
    }
}
