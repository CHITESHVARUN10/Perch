import AppKit
import Carbon.HIToolbox

/// Listens for the brightness and volume keys.
@MainActor
final class KeyboardControls {
    enum Key { case brightnessDown, brightnessUp, volumeDown, volumeUp, mute }

    /// Returns false to let macOS handle the key.
    private let onPress: (Key) -> Bool
    private var tap: CFMachPort?
    private var repeater: Timer?

    init(onPress: @escaping (Key) -> Bool) { self.onPress = onPress }

    // MARK: F1 and F2, as plain function keys. These need no permission.

    func startFunctionKeys(_ hotKeys: HotKeys) {
        hotKeys.add(kVK_F1) { [weak self] in self?.functionKey(.brightnessDown, isPressed: $0) }
        hotKeys.add(kVK_F2) { [weak self] in self?.functionKey(.brightnessUp, isPressed: $0) }
    }

    private func functionKey(_ key: Key, isPressed: Bool) {
        repeater?.invalidate()
        guard isPressed else { return }
        _ = onPress(key)
        // Shortcuts don't repeat while held, so do it here. The limit covers the whole range,
        // and stops it if macOS never reports the release.
        let end = Date(timeIntervalSinceNow: 3)
        let timer = Timer(fire: Date(timeIntervalSinceNow: 0.4), interval: 0.08, repeats: true) { [weak self] timer in
            if end < Date() { timer.invalidate() }
            MainActor.assumeIsolated { _ = self?.onPress(key) }
        }
        RunLoop.main.add(timer, forMode: .common)
        repeater = timer
    }

    // MARK: Media keys and volume knobs. These need Accessibility permission.

    private var mediaKeysWork: Bool { tap != nil }

    func start() {
        startMediaKeys()
        // Sent whenever an app is allowed or removed in the Accessibility list.
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))  // the new answer arrives slightly later
                self?.startMediaKeys()
            }
        }
        // Without this the knob silently does nothing, so ask once instead of waiting to be found.
        let asked = "askedForAccessibility"
        if tap == nil, !UserDefaults.standard.bool(forKey: asked) {
            UserDefaults.standard.set(true, forKey: asked)
            requestPermission()
        }
    }

    /// Only watches media keys. Typing is never seen.
    func startMediaKeys() {
        let isAllowed = AXIsProcessTrusted()
        // Permission was taken away, which leaves a dead tap behind.
        if let old = tap, !isAllowed || !CFMachPortIsValid(old) {
            CFMachPortInvalidate(old)
            tap = nil
        }
        guard tap == nil, isAllowed else { return }
        let systemDefined: CGEventMask = 1 << 14
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: systemDefined, callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let address = Int(bitPattern: context)
                nonisolated(unsafe) let event = event
                let isHandled = MainActor.assumeIsolated {
                    Unmanaged<KeyboardControls>.fromOpaque(UnsafeRawPointer(bitPattern: address)!)
                        .takeUnretainedValue().mediaEvent(event, type: type)
                }
                return isHandled ? nil : Unmanaged.passUnretained(event)
            }, userInfo: me) else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        self.tap = tap
    }

    /// Shows macOS's permission prompt, then starts once it's granted.
    func requestPermission() {
        // The value of kAXTrustedCheckOptionPrompt, which Swift 6 can't reference safely.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        guard permissionCheck == nil else { return }
        permissionCheck = Task { [weak self] in
            for _ in 0..<60 {
                try? await Task.sleep(for: .seconds(2))
                self?.startMediaKeys()
                if self?.mediaKeysWork != false { break }
            }
            self?.permissionCheck = nil
        }
    }

    private var permissionCheck: Task<Void, Never>?

    private func mediaEvent(_ event: CGEvent, type: CGEventType) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard let event = NSEvent(cgEvent: event), event.type == .systemDefined, event.subtype.rawValue == 8,
              let key = Self.key(for: event.data1 >> 16 & 0xFFFF) else { return false }
        let isDown = event.data1 >> 8 & 0xFF == 0x0A
        // The release must go wherever the press went.
        if isDown { lastPressHandled = onPress(key) }
        return lastPressHandled
    }

    private var lastPressHandled = false

    private static func key(for code: Int) -> Key? {
        switch code {
        case 0: .volumeUp
        case 1: .volumeDown
        case 2: .brightnessUp
        case 3: .brightnessDown
        case 7: .mute
        default: nil
        }
    }
}
