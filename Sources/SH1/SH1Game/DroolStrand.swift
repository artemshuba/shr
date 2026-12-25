/// A thread of drool between two points of the open head. It lasts for one update.
package struct DroolStrand: Equatable, Sendable {
    /// Half of its width where both ends are above each other, Q8.
    private static let width = 24

    /// Native Q12.
    package let from, to: SIMD3<Int>
    /// Which of the three pictures of EF.TIM it shows.
    package let picture: Int
    /// How bright it is at most, of 255.
    let glow: Int

    /// Both ends in the space of the map.
    package var ends: [SIMD3<Float>] { [CombatSpace.world(from), CombatSpace.world(to)] }
    /// Half of the width in metres. The original takes the distance in Q8 from a metre in Q12, so it hardly shrinks.
    package var halfWidth: Float {
        let offset = (to &>> 4) &- (from &>> 4)
        let distance = EnemyBearing([offset.x, 0, offset.z], yaw: 0).distance
        return Float(((4096 - distance) * Self.width) >> 12) / 256
    }

    /// How bright it is of 255, in this much light of 128.
    package func brightness(light: Int) -> Int { min(glow, (glow * light) >> 6) }
}
