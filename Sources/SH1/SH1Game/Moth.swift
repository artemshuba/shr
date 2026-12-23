/// A moth of func_800CD1F4. Its place is in the disc's axes in Q12 metres, with Y down.
struct Moth: Sendable {
    private enum Phase: Int {
        /// Two ways to flutter in loops, a straight flight and the way back to the light.
        case circling = 1, weaving, straight, returning = 5
    }

    /// Around the light when the map starts: this far to every side, and up to this far above it.
    private static let spread = (side: 5 * 2048, height: 4 * 4096)
    /// Q12 metres per picture.
    private static let fastest = 256
    private static let fastestClimb = 16
    /// How the speed changes per picture.
    private static let flutter = 40, pull = 81, climb = 40

    /// Q12 metres.
    private(set) var place: SIMD3<Int>
    /// Q12 metres per picture.
    private(set) var velocity = SIMD3<Int>.zero
    private var phase = Phase.circling
    private var age = 0

    init(around light: SIMD3<Int>, random: inout CombatRandom) {
        let x = random.rand16() % (2 * Self.spread.side) - Self.spread.side
        // The remainder of a negative number stays negative, which is up.
        let y = -random.rand16() % Self.spread.height
        let z = random.rand16() % (2 * Self.spread.side) - Self.spread.side
        place = light &+ SIMD3(x, y, z)
    }

    /// Advances one picture.
    /// - Parameters:
    ///   - index: Among all moths. It shifts the loops, so that they differ.
    ///   - turnsBack: Whether it leaves its loops for the light, or the light for new loops.
    ///   - light: Where it returns to.
    mutating func step(index: Int, turnsBack: Bool, light: SIMD3<Int>, random: inout CombatRandom) {
        place &+= velocity
        velocity.x = min(max(velocity.x, -Self.fastest), Self.fastest - 1)
        velocity.y = min(max(velocity.y, 1 - Self.fastest), Self.fastest - 1)
        velocity.z = min(max(velocity.z, 1 - Self.fastest), Self.fastest - 1)

        switch phase {
        case .circling:
            flutter(index: index, shift: 5, random: &random)
            advance(until: 128 + random.rand16() % 32, turnsBack: turnsBack, random: &random)
        case .weaving:
            flutter(index: index, shift: 6, random: &random)
            advance(until: 128 + random.rand16() % 64, turnsBack: turnsBack, random: &random)
        case .straight:
            drift(&random)
            if age == 0 {
                // Both directions take the sine, so the flight is always diagonal.
                let speed = (CombatAngles.sine(random.rand16() % 4096) * 5) >> 7
                velocity.x = speed
                velocity.z = speed
            }
            advance(until: 100 + random.rand16() % 128, turnsBack: turnsBack, random: &random)
        case .returning:
            pull(towards: light)
            if age > 80 + random.rand16() % 64 || (turnsBack && age > 80) {
                loop(&random)
            } else {
                age += 1
            }
        }
    }

    private mutating func pull(towards light: SIMD3<Int>) {
        let way = CombatAngles((light &- place) / 16)
        velocity.x += (CombatAngles.sine(way.yaw) * Self.pull) >> 12
        velocity.z += (CombatAngles.sine(way.yaw + 1024) * Self.pull) >> 12
        // The slope to the light is measured from the ground.
        velocity.y += (CombatAngles.sine(1024 - way.pitch) * Self.climb) >> 12
    }

    private mutating func flutter(index: Int, shift: Int, random: inout CombatRandom) {
        drift(&random)
        velocity.x += (CombatAngles.sine((age + index) << 5) * Self.flutter) >> 12
        velocity.z += (CombatAngles.sine(((age + index) << shift) + 1024) * Self.flutter) >> 12
    }

    private mutating func drift(_ random: inout CombatRandom) {
        velocity.y += random.rand16() % 9 - 4
        velocity.y = min(max(velocity.y, -Self.fastestClimb), Self.fastestClimb)
    }

    private mutating func advance(until end: Int, turnsBack: Bool, random: inout CombatRandom) {
        if end < age { loop(&random) } else { age += 1 }
        guard turnsBack else { return }

        phase = .returning
        age = 0
    }

    private mutating func loop(_ random: inout CombatRandom) {
        phase = Phase(rawValue: 1 + random.rand16() % 3) ?? .circling
        age = 0
    }
}
