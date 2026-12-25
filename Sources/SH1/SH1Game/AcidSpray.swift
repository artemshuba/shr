import SH1Assets

/// A drop of the spray where a stream of acid hits, sharedFunc_800CBE54 and sharedFunc_800CC004 in acid.c.
package struct AcidSpray: Equatable, Sendable {
    /// How many come from one hit.
    static let count = 12
    /// Q12 seconds: how long it lasts, how long it gets brighter, and the most of that it can have behind it at first.
    private static let life = 5734, rise = 1638, head = 1433
    /// Half of a metre around the hit.
    private static let spread = 2048
    /// The largest half of a side, and the part of it that varies. Q12 metres
    private static let size = 1843, leastShare = 2048
    /// Q12 seconds in which the brightness would fall to nothing.
    private static let fall = 4096

    /// Native Q12.
    package let native: SIMD3<Int>
    /// Whether it is drawn over Harry instead of the wall or the floor.
    package let isOnHarry: Bool
    private var time: Int
    private let size: Int
    /// In 1/128 of the picture, at its height.
    private let strength: Int

    package var point: SIMD3<Float> { native.rendered }
    /// Half of a side, metres.
    package var radius: Float {
        GroanerMovement.metres((size * (((time >> 1) << 12) / Self.life + 2048)) >> 12)
    }
    /// Which of the four pictures of a drop.
    package var picture: Int { ~strength & 3 }

    init(at place: SIMD3<Int>, isOnHarry: Bool, random: inout CombatRandom) {
        func scatter(_ value: Int) -> Int { value + random.rand16(.acid) % Self.spread - Self.spread / 2 }
        let x = scatter(place.x), y = scatter(place.y), z = scatter(place.z)
        native = [x, y, z]
        self.isOnHarry = isOnHarry
        time = random.rand16(.acid) % Self.head
        size = (Self.size * (Self.leastShare + random.rand16(.acid) % Self.leastShare)) >> 12
        strength = 64 + random.rand16(.acid) % 64
    }

    /// - Returns: Whether it is still there.
    mutating func advance(_ delta: Int) -> Bool {
        time += delta
        return time <= Self.life
    }

    /// In 1/128 of the picture.
    /// - Parameter light: Where it is, in the same unit.
    package func brightness(light: Int) -> Int {
        let level =
            time > Self.rise ? strength - strength * (time - Self.rise) / Self.fall : strength * time / Self.rise
        return (level * light) >> 8
    }
}
