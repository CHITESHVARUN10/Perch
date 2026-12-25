import ColorSync
import CoreGraphics
import CPrivate
import Foundation

public struct DisplayError: Error, CustomStringConvertible {
    public let description: String
}

public struct Display: Hashable, Sendable {
    public let id: CGDirectDisplayID

    public init(id: CGDirectDisplayID) { self.id = id }

    public static func online() -> [Display] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map(Display.init)
    }

    /// Stays the same across reconnects and restarts, unlike `id`.
    public var uuid: String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    public var currentMode: DisplayMode? { CGDisplayCopyDisplayMode(id).map { DisplayMode($0) } }

    /// Every mode, including HiDPI ones macOS hides from its public list.
    public var modes: [DisplayMode] {
        let all = privateModes()
        return all.isEmpty ? publicModes().map { DisplayMode($0) } : all
    }

    public enum Persistence {
        /// macOS undoes the change when this process exits, even if it crashes.
        case untilAppExits
        /// macOS remembers the change across logins.
        case permanent
    }

    public func apply(_ mode: DisplayMode, _ persistence: Persistence) throws {
        // Mode IDs can be reassigned on reconnect, so look the mode up again.
        let all = privateModes()
        let privateMode = all.first { $0.isDesktopUsable && $0.looksSame(as: mode) }
        let publicMode = all.isEmpty ? publicModes().first { DisplayMode($0).looksSame(as: mode) } : nil
        guard privateMode != nil || publicMode != nil else {
            throw DisplayError(description: "The display no longer offers this mode.")
        }
        var config: CGDisplayConfigRef?
        try check(CGBeginDisplayConfiguration(&config), "start the change")
        do {
            let result = privateMode.map { PrivateDisplayModeConfigure(config, id, $0.id) }
                ?? CGConfigureDisplayWithDisplayMode(config, id, publicMode, nil)
            try check(result, "select the mode")
        } catch {
            CGCancelDisplayConfiguration(config)
            throw error
        }
        let option: CGConfigureOption = persistence == .permanent ? .permanently : .forAppOnly
        try check(CGCompleteDisplayConfiguration(config, option), "apply the mode")
    }

    private func privateModes() -> [DisplayMode] {
        (0..<PrivateDisplayModeCount(id)).compactMap { index in
            var mode = PrivateDisplayMode()
            guard PrivateDisplayModeGet(id, index, &mode), mode.width > 0, mode.density > 0 else { return nil }
            return DisplayMode(id: Int32(mode.mode), width: Int(mode.width), height: Int(mode.height),
                               pixelWidth: Int(Float(mode.width) * mode.density),
                               pixelHeight: Int(Float(mode.height) * mode.density),
                               refreshRate: Double(mode.refreshRate),
                               isDesktopUsable: mode.flags & 1 != 0)
        }
    }

    private func publicModes() -> [CGDisplayMode] {
        // Without this option macOS leaves HiDPI variants out of the list.
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        return CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? []
    }

    private func check(_ error: CGError, _ action: String) throws {
        guard error == .success else {
            throw DisplayError(description: "Couldn't \(action) (CoreGraphics error \(error.rawValue)).")
        }
    }
}
