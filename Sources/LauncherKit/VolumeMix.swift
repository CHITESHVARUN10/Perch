/// One overall volume for several speakers that keeps the balance between them.
public struct VolumeMix: Equatable, Sendable {
    public private(set) var master: Double
    /// Each speaker's share of the master volume, up to 1.
    private var balance: [Double]

    public init(levels: [Double]) {
        master = levels.max() ?? 0
        balance = levels.map { [master] in master > 0 ? $0 / master : 1 }
    }

    public var levels: [Double] { balance.map { $0 * master } }

    public mutating func setMaster(_ value: Double) { master = min(max(value, 0), 1) }

    /// Takes over levels changed elsewhere. Small differences are rounding by the speakers,
    /// and at zero the old balance is kept so turning back up restores it.
    public mutating func update(to new: [Double]) {
        if new.count == balance.count, zip(new, levels).allSatisfy({ abs($0 - $1) <= 0.015 }) { return }
        if new.count == balance.count, new.allSatisfy({ $0 == 0 }) { return setMaster(0) }
        self = VolumeMix(levels: new)
    }
}
