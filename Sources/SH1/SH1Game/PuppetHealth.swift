import SH1Assets

/// PuppetNurse_DamageHandle and the end of a puppet. The first fall leaves up to 120 HP. A second hit takes them.
struct PuppetHealth: Sendable {
    /// field_118
    enum Phase: Int, Sendable {
        case standing, down, beaten
    }

    /// Q12 HP that knock it over and Q12 HP of one hit that always make it stagger.
    private static let fallLimit = 120 * 4096, staggerHit = 320 * 4096
    /// A push faster than 1 m/s from more than Q12_ANGLE(10) off its nose throws it over.
    private static let throwSpeed = 4096, throwAngle = 113

    private(set) var amount: Int
    /// field_114. Damage since it last staggered.
    private(set) var strain = 0
    private(set) var phase = Phase.standing
    /// Harry has left the dead body and it bleeds. Nothing touches it any more.
    private(set) var gone = false
    /// See ``CombatEnemy/isCrossedOff``.
    private(set) var isCrossedOff = false
    /// Damage that waits for the next update.
    private var pending = 0
    private var push = SIMD3<Int>.zero
    private var attack = 0

    init(_ traits: PuppetTraits) {
        amount = traits.health
    }

    mutating func hit(_ damage: Int, attack: Int, push: SIMD3<Int> = .zero) {
        pending += damage
        self.push &+= push
        self.attack = attack
    }

    /// Before the control. A finished puppet still cries.
    mutating func receive(
        _ puppet: inout PuppetControl, random: inout CombatRandom, cry: (PuppetCry) -> Void
    ) {
        let damage = pending, push = push
        pending = 0
        self.push = .zero
        guard damage > 0 else { return }

        if let sound = PuppetCry(hitBy: attack) { cry(sound) }
        switch phase {
        case .standing:
            puppet.push = push
            strain += damage
            amount = max(0, amount - damage)
            if amount <= Self.fallLimit {
                phase = .down
                puppet.enter(Self.throwsOver(push, facing: puppet.yaw) ? .fall : .kneel)
                if amount == 0 { isCrossedOff = puppet.difficulty.removesEnemy(random: &random) }
            } else if puppet.state != .stagger && (strain > puppet.traits.stagger || damage > Self.staggerHit) {
                strain = 0
                puppet.enter(.stagger)
            }
        case .down:
            phase = .beaten
            guard amount != 0 else { break }

            cry(.moan)
            amount = 0
            isCrossedOff = puppet.difficulty.removesEnemy(random: &random)
            if puppet.clock.motion == .lie && puppet.clock.active { puppet.clock.link(.jolt) }
        case .beaten: break
        }
    }

    /// PuppetNurse_Control3_4. Returns the blood under a dead body once Harry aims elsewhere.
    mutating func lie(_ puppet: inout PuppetControl, targeted: Bool, in scene: PuppetScene) -> BloodLayout? {
        if puppet.step == .entry {
            // A stagger ends first.
            if puppet.clock.motion == .stagger && puppet.clock.active { return nil }

            scene.cry(.groan)
            puppet.clock.link(puppet.state == .fall ? .fall : .kneel)
            puppet.fallen = true
            puppet.step = .first
        }

        var pool: BloodLayout?
        let motion = puppet.clock.motion, active = puppet.clock.active
        if motion == .sink || (active && (motion == .lie || motion == .lieSunk)) {
            if !targeted && amount == 0 {
                amount = -1
                gone = true
                pool = puppet.state == .fall ? .puppetFallen : .puppetKneeling
            } else if motion == .lieSunk && amount > 0 {
                puppet.clock.link(.sink)
            }
        }
        puppet.accelerate(to: 0, by: PuppetControl.brake, delta: scene.delta)
        return pool
    }

    /// PuppetNurse_SomeAngleCheck
    private static func throwsOver(_ push: SIMD3<Int>, facing yaw: Int) -> Bool {
        let strength = ((push.x * push.x) >> 12) + ((push.y * push.y) >> 12) + ((push.z * push.z) >> 12)
        let angle = abs(GroanerMovement.signed(CombatAngles.angle(push.x, push.z) - yaw))
        return strength > throwSpeed && angle > throwAngle
    }
}
