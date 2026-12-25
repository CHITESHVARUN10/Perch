import Carbon.HIToolbox
import Foundation

/// Global keyboard shortcuts. macOS delivers these without any permission.
@MainActor
final class HotKeys {
    private var handlers: [UInt32: (_ isPressed: Bool) -> Void] = [:]
    private var references: [UInt32: EventHotKeyRef] = [:]
    private var nextID: UInt32 = 1

    init() {
        var events = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        // Lives as long as the app, so the unretained pointer stays valid.
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return noErr }
            var hotKey = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
            let id = hotKey.id
            let isPressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let address = Int(bitPattern: context)
            MainActor.assumeIsolated {
                Unmanaged<HotKeys>.fromOpaque(UnsafeRawPointer(bitPattern: address)!)
                    .takeUnretainedValue().handlers[id]?(isPressed)
            }
            return noErr
        }, events.count, &events, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    /// Returns an ID for `remove`, or nil if macOS refused the shortcut.
    @discardableResult
    func add(_ keyCode: Int, modifiers: Int = 0, handler: @escaping (_ isPressed: Bool) -> Void) -> UInt32? {
        let id = nextID
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: 0x5452_494F, id: id),
                                         GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else {
            NSLog("Perch couldn't claim key \(keyCode) with modifiers \(modifiers) (error \(status))")
            return nil
        }
        nextID += 1
        handlers[id] = handler
        references[id] = reference
        return id
    }

    func remove(_ id: UInt32) {
        handlers[id] = nil
        if let reference = references.removeValue(forKey: id) { UnregisterEventHotKey(reference) }
    }
}
