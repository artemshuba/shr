/// An insect on the ground at the dead end, which runs from Harry's feet. func_800CE544.
struct Crawler: Sendable {
    private enum Phase: Int {
        case wandering = 1, resting, straight, returning, fleeing, startled
    }

    /// Half a metre around its group when the map starts.
    private static let spread = 4096
    /// Q12 metres per picture.
    private static let fastest = 20, fleeing = 64

    /// The middle of its group.
    let home: SIMD2<Int>
    /// X and Z in the disc's axes, in Q12 metres.
    private(set) var place: SIMD2<Int>
    /// Q12 metres per picture.
    private(set) var velocity = SIMD2<Int>.zero
    private var phase = Phase.wandering
    private var age = 0

    init(home: SIMD2<Int>, random: inout CombatRandom) {
        self.home = home
        let x = random.rand16() % Self.spread - Self.spread / 2
        place = home &+ SIMD2(x, random.rand16() % Self.spread - Self.spread / 2)
    }

    /// Advances one picture.
    mutating func step(player: SIMD2<Int>, isDisturbed: Bool, random: inout CombatRandom) {
        place &+= velocity

        switch phase {
        case .wandering: wander(isDisturbed: isDisturbed, random: &random)
        case .resting: rest(isDisturbed: isDisturbed, random: &random)
        case .straight: goStraight(isDisturbed: isDisturbed, random: &random)
        case .returning: goHome(isDisturbed: isDisturbed, random: &random)
        case .fleeing: flee(from: player, isDisturbed: isDisturbed)
        case .startled: startle(isDisturbed: isDisturbed, random: &random)
        }

        let limit = phase == .fleeing ? Self.fleeing : Self.fastest
        velocity.clamp(lowerBound: SIMD2(repeating: -limit), upperBound: SIMD2(repeating: limit))
    }

    private mutating func wander(isDisturbed: Bool, random: inout CombatRandom) {
        age += 1
        if isDisturbed {
            if random.rand16() % 2 != 0 { start(.fleeing) } else { phase = .startled }
        }
        if age > 100 + random.rand16() % 128 { start(random.rand16() % 2 == 0 ? .wandering : .returning) }
        jitter(&random)
    }

    private mutating func rest(isDisturbed: Bool, random: inout CombatRandom) {
        age += 1
        if isDisturbed { start(.fleeing) }
        jitter(&random)
        if age > 100 + random.rand16() % 128 {
            start(random.rand16() % 2 == 0 ? .straight : .returning)
            head(towards: random.rand16() % 4096, speedShift: 8)
        }
    }

    private mutating func goStraight(isDisturbed: Bool, random: inout CombatRandom) {
        age += 1
        if age > 100 + random.rand16() % 128 {
            start(.resting)
            velocity = .zero
        }
        if isDisturbed { start(.fleeing) }
    }

    private mutating func goHome(isDisturbed: Bool, random: inout CombatRandom) {
        age += 1
        head(towards: Self.angle(home &- place), speedShift: 8)
        if isDisturbed { start(random.rand16() % 2 == 0 ? .fleeing : .startled) }
        if age > 192 {
            start(random.rand16() % 2 == 0 ? .wandering : .resting)
            velocity = .zero
        }
    }

    private mutating func flee(from player: SIMD2<Int>, isDisturbed: Bool) {
        if age == 0 { head(towards: Self.angle(place &- player), speedShift: 4) }
        if isDisturbed { age = 0 }
        if age > 16 { start(.resting) }
        age += 1
    }

    private mutating func startle(isDisturbed: Bool, random: inout CombatRandom) {
        age += 1
        if age > 20 + random.rand16() % 2 {
            if isDisturbed {
                start(random.rand16() % 2 == 0 ? .fleeing : .startled)
            } else {
                phase = random.rand16() % 2 == 0 ? .wandering : .returning
            }
        }
        jitter(&random)
    }

    private mutating func start(_ next: Phase) {
        phase = next
        age = 0
    }

    private mutating func jitter(_ random: inout CombatRandom) {
        velocity.x += random.rand16() % 9 - 4
        velocity.y += random.rand16() % 9 - 4
    }

    /// Three times the unit vector, divided by a power of two.
    private mutating func head(towards angle: Int, speedShift: Int) {
        velocity = [
            (CombatAngles.sine(angle) * 3) >> speedShift, (CombatAngles.sine(angle + 1024) * 3) >> speedShift,
        ]
    }

    private static func angle(_ way: SIMD2<Int>) -> Int { CombatAngles.angle(way.x, way.y) }
}
