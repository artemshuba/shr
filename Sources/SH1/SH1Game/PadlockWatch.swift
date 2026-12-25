import SH1Assets
import simd

/// sharedFunc_800D2E94_0_s00: the ``Padlock`` is a target only for a Harry with a weapon who stands in front of it.
struct PadlockWatch: Sendable {
    enum Change: Equatable, Sendable {
        /// The lock takes its slot with this health.
        case appears(health: Int)
        case leaves
        case breaks
    }

    /// The original's metres, Q12. Beyond them the lock is as good as new.
    private static let easternEdge = -255 * 4096, northernEdge = -100 * 4096, southernEdge = -110 * 4096
    private static let reach = 2 * 4096

    /// Nil while Harry is far away.
    private var health: Int?

    /// Looks once for each picture.
    ///
    /// - Parameters:
    ///   - harry: Where he is in the original's space, Q12.
    ///   - lock: The health of the lock while it is in its slot.
    ///   - canBreak: Whether Harry holds a weapon and the lock is all that keeps the gate shut.
    mutating func look(harry: SIMD3<Int>, lock: Int?, canBreak: Bool) -> Change? {
        guard harry.x < Self.easternEdge, harry.z > Self.southernEdge, harry.z < Self.northernEdge else {
            health = nil
            return lock == nil ? nil : .leaves
        }

        let left = lock ?? health ?? Padlock.fullHealth
        health = left
        guard left > 0 else { return lock == nil ? nil : .breaks }

        let offset = SIMD2(harry.x - Padlock.place.x, harry.z - Padlock.place.z)
        let isNear = (offset &* offset).wrappedSum() < Self.reach * Self.reach
        if isNear && canBreak { return lock == nil ? .appears(health: left) : nil }
        return lock == nil ? nil : .leaves
    }
}
