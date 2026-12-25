import CPrivate
import CoreGraphics
import Foundation

/// Controls a monitor's own settings over the display cable (DDC/CI).
/// The bus is slow, so all traffic runs on a background queue.
public final class MonitorControl: @unchecked Sendable {
    public enum Setting: UInt8, Sendable {
        case brightness = 0x10
        case contrast = 0x12
        case volume = 0x62
    }

    public struct Level: Equatable, Sendable {
        public let value: Int
        public let maximum: Int

        public init(value: Int, maximum: Int) {
            self.value = value
            self.maximum = maximum
        }

        public var fraction: Double { maximum > 0 ? Double(value) / Double(maximum) : 0 }

        /// Moves by 5% per step, landing on multiples of 5%.
        public func stepped(by steps: Int) -> Level {
            let position = fraction * 20
            let start = steps > 0 ? (position + 0.001).rounded(.down) : (position - 0.001).rounded(.up)
            let new = min(max(start + Double(steps), 0), 20) / 20
            return Level(value: Int((new * Double(maximum)).rounded()), maximum: maximum)
        }
    }

    private static let chip: UInt32 = 0x37
    private static let hostAddress: UInt32 = 0x51

    private let queue = DispatchQueue(label: "Perch.MonitorControl", qos: .userInitiated)
    private let vendor: UInt32
    private let model: UInt32
    private let lock = NSLock()
    private var pending: [Setting: Int] = [:]  // guarded by lock
    private var service: CFTypeRef?            // used only on queue

    public init(display: Display) {
        vendor = CGDisplayVendorNumber(display.id)
        model = CGDisplayModelNumber(display.id)
    }

    /// Nil when the monitor doesn't support the setting.
    public func read(_ setting: Setting) async -> Level? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.readNow(setting)) }
        }
    }

    /// Returns at once. While a slider moves, only the newest value is sent.
    public func write(_ setting: Setting, value: Int) {
        lock.withLock { pending[setting] = value }
        queue.async {
            guard let value = self.lock.withLock({ self.pending.removeValue(forKey: setting) }) else { return }
            let packet = Self.writePacket(setting, value: value)
            if !self.send(packet) { self.send(packet) }
        }
    }

    private func readNow(_ setting: Setting) -> Level? {
        // Monitors often miss a request, so retrying is normal.
        for _ in 0..<4 {
            guard send(Self.readPacket(setting)), let service else { continue }
            var reply = [UInt8](repeating: 0, count: 11)
            let result = IOAVServiceReadI2C(service, Self.chip, Self.hostAddress, &reply, UInt32(reply.count))
            if result == kIOReturnSuccess, let level = Self.parse(reply, for: setting) { return level }
        }
        return nil
    }

    @discardableResult
    private func send(_ packet: [UInt8]) -> Bool {
        if service == nil { service = findService() }
        guard let service else { return false }
        let result = IOAVServiceWriteI2C(service, Self.chip, Self.hostAddress, packet, UInt32(packet.count))
        usleep(50_000)  // DDC/CI asks for a pause between messages
        // The connection is replaced after sleep or unplugging, so look it up again next time.
        if result != kIOReturnSuccess { self.service = nil }
        return result == kIOReturnSuccess
    }

    /// Finds the connection whose monitor identifies itself as this display.
    /// Two identical monitors can't be told apart this way.
    private func findService() -> CFTypeRef? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"),
                                           &iterator) == kIOReturnSuccess else { return nil }
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard let candidate = IOAVServiceCreateWithService(nil, entry) else { continue }
            var data: CFData?
            guard IOAVServiceCopyEDID(candidate, &data) == kIOReturnSuccess, let data else { continue }
            let edid = [UInt8](data as Data)
            guard edid.count >= 12 else { continue }
            if UInt32(edid[8]) << 8 | UInt32(edid[9]) == vendor,
               UInt32(edid[11]) << 8 | UInt32(edid[10]) == model { return candidate }
        }
        return nil
    }

    static func readPacket(_ setting: Setting) -> [UInt8] {
        withChecksum([0x82, 0x01, setting.rawValue])
    }

    static func writePacket(_ setting: Setting, value: Int) -> [UInt8] {
        let value = UInt16(clamping: value)
        return withChecksum([0x84, 0x03, setting.rawValue, UInt8(value >> 8), UInt8(value & 0xFF)])
    }

    private static func withChecksum(_ bytes: [UInt8]) -> [UInt8] {
        bytes + [bytes.reduce(0x6E ^ 0x51, ^)]
    }

    static func parse(_ reply: [UInt8], for setting: Setting) -> Level? {
        guard reply.count == 11, reply[2] == 0x02, reply[3] == 0, reply[4] == setting.rawValue,
              reply[0..<10].reduce(0x50, ^) == reply[10] else { return nil }
        return Level(value: Int(reply[8]) << 8 | Int(reply[9]), maximum: Int(reply[6]) << 8 | Int(reply[7]))
    }
}
