import SH1Assets

typealias PuppetPlayback = EnemyPlayback<PuppetMotion>

/// Mind and legs of one Puppet Nurse or Doctor, without its health, hull and contacts.
struct PuppetControl: Sendable {
    /// Native control IDs.
    enum State: Int, Sendable {
        case slash = 1, stagger
        /// It falls over, or goes down on its knees and then to the ground.
        case fall, kneel
        case grab
        case twitch, shudder
        /// It waits and steps back after a hold, or after a slash that found Harry held.
        case withdraw
        case patrol
        /// It sways on the spot until it notices Harry.
        case sway
        /// It walks around its spot until it notices Harry.
        case wander
        case chase
        /// A grab that caught nobody.
        case miss
    }

    /// Native state steps. Their meaning depends on the state.
    enum Step: Int, Sendable {
        case entry, first, second
    }

    /// PuppetNurse_Init. The maps pick it with the spawn step.
    enum Spawn: CaseIterable, Sendable {
        case wandering, swaying, patrolling

        fileprivate var state: State {
            switch self {
            case .wandering: .wander
            case .swaying: .sway
            case .patrolling: .patrol
            }
        }
    }

    /// Q12_ANGLE(5). It turns no further towards its heading.
    private static let headingError = 56
    /// 90 degrees a second.
    private static let headingRate = 1024
    /// Q12_ANGLE(45), the slowest turn towards Harry in a second. Twice the angle to him comes on top.
    static let facingRate = 512
    /// The braking of a puppet that does not walk, 4 m/s².
    static let brake = 16384

    let traits: PuppetTraits
    let difficulty: CombatDifficulty
    var state: State
    var step = Step.entry
    var clock: PuppetPlayback
    var speed = 0
    private(set) var fallSpeed = 0
    var yaw: Int
    /// field_11C, the way it turns to.
    var heading = 0
    /// field_104. Slash: the time until it may cry. Grab: the time in this step. Withdraw: the time until it moves.
    var timer = 0
    /// field_11A. While positive it knows of Harry without seeing him.
    var alert = 0
    /// field_11E. Somebody held Harry when the last slash began, or he was safe from new attacks.
    var spared = false
    /// PuppetNurseFlag_0. Harry was under attack at the end of the last update, by anyone.
    var landed = false
    /// It lies or falls for good. Harry can finish it with a kick or a stomp.
    var fallen = false
    /// What is left of a hit's push. Q12 m/s before the factor of its kind.
    var push = SIMD3<Int>.zero
    /// field_108 and field_10C, native X and Z.
    let home: SIMD2<Int>

    var pausing: Bool { clock.motion == .pause || clock.motion == .stand }
    /// Every motion that ends in ``PuppetMotion/stand`` hands over here.
    var settled: Bool { isLinking(to: .stand) }

    init(
        at point: SIMD2<Int> = .zero, yaw: Int, spawn: Spawn, traits: PuppetTraits, difficulty: CombatDifficulty,
        tracks: EnemyTracks<PuppetMotion>
    ) {
        self.traits = traits
        self.difficulty = difficulty
        self.yaw = yaw
        home = point
        state = spawn.state
        clock = PuppetPlayback(.pause, tracks: tracks)
        clock.link(.pause)
    }

    func isLinking(to motion: PuppetMotion) -> Bool { clock.motion == motion && !clock.active }

    mutating func enter(_ next: State) {
        state = next
        step = .entry
    }

    /// Chara_MoveSpeedUpdate
    mutating func accelerate(to limit: Int, by rate: Int, delta: Int) {
        let change = (delta * rate) >> 12
        speed = speed > limit ? max(limit, speed - change) : min(limit, speed + change)
    }

    mutating func turn(toHeading delta: Int) {
        let error = GroanerMovement.signed(heading - yaw)
        guard abs(error) > Self.headingError else { return }

        yaw += error.signum() * ((delta * Self.headingRate) >> 12)
    }

    /// Turns to Harry unless he is closer to its nose than `error`.
    mutating func face(_ harry: EnemyBearing, within error: Int, delta: Int) {
        let angle = abs(harry.turn)
        guard angle > error else { return }

        let change = (delta * (angle * 2 + Self.facingRate)) >> 12
        yaw += harry.turn > 0 ? change : -change
    }

    /// sharedFunc_800CF294. Whether it knows of Harry. `distance` only matters to its ears.
    mutating func senses(_ harry: EnemyBearing, at distance: Int, in scene: PuppetScene) -> Bool {
        let senses = PuppetSenses(scene.view.light, scale: traits.sight)
        if alert > 0 { alert -= scene.delta }
        if StalkerSenses.hears(scene.view.noise, at: distance, keenness: senses.keenness) {
            alert = PuppetSenses.memory
        }

        return (senses.sight.covers(harry) && !scene.hidden()) || alert > 0
    }

    /// The first half of sharedFunc_800D03E4. Returns the native Q12 displacement.
    mutating func travel(_ time: CombatStep) -> SIMD3<Int> {
        let x = ((traits.push * push.x) >> 12) + ((speed * CombatAngles.sine(yaw)) >> 12)
        let z = ((traits.push * push.z) >> 12) + ((speed * CombatAngles.sine(yaw + 1024)) >> 12)
        let pace = CombatRoot.q12(((x * x) >> 12) + ((z * z) >> 12))
        fallSpeed += time.gravityQ12

        let offset = EnemyStride.offset(speed: pace, delta: time.delta, along: CombatAngles.angle(x, z))
        return [offset.x, (time.delta * fallSpeed) >> 12, offset.y]
    }

    /// The second half. A push loses half of its speed on every PAL poll.
    mutating func integrate(at p: SIMD3<Int>, move: CombatMove, poll: Bool) -> SIMD3<Int> {
        var next = p &+ move.offset
        if next.y > move.height {
            next.y = move.height
            fallSpeed = 0
        }
        yaw = GroanerMovement.signed(yaw)
        if poll { push = [Self.fade(push.x), Self.fade(push.y), Self.fade(push.z)] }
        return next
    }

    private static func fade(_ speed: Int) -> Int {
        let half = CombatRoot.q12(((speed * speed) >> 12) >> 2)
        return speed > 0 ? half : -half
    }
}
