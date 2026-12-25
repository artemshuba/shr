import SHCore
import SH1Assets

/// Harry held by an enemy: on the ground under a Romper, player states
/// 37...44, by the legs in a Stalker's arms, states 14, 15, 21 and 22, or
/// around the torso by a puppet, states 10, 13, 16 and 20, or by the neck in
/// Cybil's hands, states 32 and 33.
/// The Romper owns the point where he lies and drives his landing. Harry owns
/// the struggle, and the enemy lets go once `holding` drops.
struct PlayerPin: Sendable {
    enum Hold: Sendable {
        case ground, legs, torso, neck

        /// Only attacks 54, 49, 56 and 66 hold Harry.
        init?(attack: Int) {
            switch attack {
            case RomperGrab.attack.rawValue: self = .ground
            case StalkerGrab.attack.rawValue: self = .legs
            case PuppetGrab.attack.rawValue: self = .torso
            case MonsterCybilControl.grab.rawValue: self = .neck
            default: return nil
            }
        }

        var attack: MeleeSweep.Attack {
            switch self {
            case .ground: RomperGrab.attack
            case .legs: StalkerGrab.attack
            case .torso: PuppetGrab.attack
            case .neck: MonsterCybilControl.grab
            }
        }

        /// From the weapon rows of the attacks.
        var hurtSound: CombatCue { self == .ground ? .wound : .beak }

        var bank: HarryReaction {
            switch self {
            case .ground: .pinned
            case .legs: .legs
            case .torso: .embraced
            case .neck: .strangled
            }
        }

        /// The farthest distance between the two origins, Q12(0.65), Q12(0.8), Q12(1) and Q12(1.5).
        fileprivate var reach: Int {
            switch self {
            case .ground: 2662
            case .legs: 3276
            case .torso: 4096
            case .neck: 6144
            }
        }
    }

    /// Which way Harry faced when he was caught.
    enum Side: Int, Sendable {
        case front, back
    }

    enum Stage: Int, Sendable {
        case landing, held, released, rising
    }

    /// The enemy as the previous NPC update left it, in Q12. Only a Romper
    /// has a clock and a spot for Harry.
    struct Captor {
        let point: SIMD2<Int>
        let yaw: Int
        var time = 0  // its animation clock, on the landing row
        var spot: SIMD2<Int>?  // D_800C4610, the reachable point for Harry
    }

    /// The part of Harry's transform that the pin moves.
    struct Placement: Equatable {
        var point: SIMD2<Int>  // native X/Z
        var yaw: Int
    }

    /// Radii and the outer cylinder's offset. The strike volume keeps its
    /// height and stays on Harry's origin.
    struct Body: Equatable, Sendable {
        static let standing = Body(outer: 1228, inner: 942)

        var outer: Int
        var inner: Int
        var offset = SIMD2<Int>.zero
    }

    struct Outcome: Equatable {
        /// CharaFlag_Unk4 was written on this update.
        var protects = false
        /// The hold broke by distance, which also stops the Romper.
        var stopsCaptor = false
        /// Harry is on his feet. Normal control resumes on the next update.
        var finished = false
    }

    /// JACK lands on keys 8...14 while Harry plays the seven matching keys.
    private static let landingLead = 8 * 4096
    /// g_Harry_PinnedAnimCylinderOffsets, 0.08 m steps behind the origin.
    private static let slide = [327, 655, 983, 1310, 1638, 1966, 1966, 0]
    /// Q12_ANGLE(11.25), the turn and the snap distance of one update.
    private static let turn = 128
    /// Q12(0.05) snaps. A longer approach moves one unit further per update.
    private static let approach = 204
    /// Q12(15). It times the last movements and sets their speed.
    private static let fading = 15 * 4096
    /// Q12(0.3) is restored over 21 keys of the release.
    private static let releaseKeys = 21

    let hold: Hold
    let side: Side
    private(set) var stage: Stage
    private(set) var playback: CombatPlayback
    /// The pose under the current link. The landing blends from Harry's own.
    private(set) var origin: PoseSample?
    private(set) var body = Body.standing
    /// g_Player_GrabReleaseInputTimer, time credited to new presses.
    private(set) var struggle = 0
    /// player.afkTimer after a death in the hold.
    private(set) var fade = 0
    // Player_ExtraStateSet leaves the old row playing. The next update links.
    private var entered = false

    /// The enemy reads attackReceived. It survives the update that ends the
    /// hold and is cleared on the following one.
    var holding: Bool { stage == .landing || stage == .held || (stage == .released && entered) }

    /// Game over is due on the next update.
    func expired(health: Int) -> Bool { outlivesHarry && health <= 0 && fade <= 0 }

    /// A Romper keeps a dead Harry. Anywhere else he falls at once.
    var outlivesHarry: Bool { hold == .ground && stage == .held }

    /// The enemy's yaw relative to Harry's. Within a quarter turn it came
    /// from behind. Only the hold on the ground has a landing.
    init(_ hold: Hold, heading: Int) {
        self.hold = hold
        side = (1024..<3072).contains(heading & 4095) ? .front : .back
        stage = hold == .ground ? .landing : .held
        playback = Self.playback(hold, stage, side)
    }

    /// Easy, normal and hard. Only new presses count, there is no passive share.
    static func threshold(_ hold: Hold, _ side: Side, _ difficulty: CombatDifficulty) -> Int {
        let front = side == .front
        let easy =
            switch hold {
            case .ground: front ? 800 : 1200
            case .legs: front ? 700 : 800
            case .torso: front ? 800 : 1000
            case .neck: 3600
            }
        return switch difficulty {
        case .easy: easy
        case .normal: easy * 2
        case .hard: easy * 3
        }
    }

    /// MAP2_S02 rows 7–14, MAP7_S02 rows 6–9, MAP3_S03 rows 6–9 and MAP6_S04 row 13 of Harry's table. That map has
    /// nothing for the end of the hold.
    private static func playback(_ hold: Hold, _ stage: Stage, _ side: Side) -> CombatPlayback {
        let front = side == .front
        switch hold {
        case .ground:
            let keys =
                switch stage {
                case .landing: front ? 805...811 : 826...832
                case .held: front ? 812...825 : 833...846
                case .released: front ? 847...873 : 874...900
                case .rising: front ? 901...918 : 919...934
                }
            return CombatPlayback(CombatClip(keys, 15), linkRate: 15, loops: stage == .held)
        case .legs:
            let keys =
                stage == .held ? (front ? 790...807 : 808...825) : (front ? 826...843 : 844...861)
            return CombatPlayback(CombatClip(keys, 18), linkRate: 8, loops: stage == .held)
        case .torso:
            return stage == .held
                ? CombatPlayback(CombatClip(front ? 790...824 : 825...858, 18), linkRate: 8, loops: true)
                : CombatPlayback(CombatClip(front ? 859...892 : 893...926, 24), linkRate: 30, loops: false)
        case .neck:
            return CombatPlayback(CombatClip(923...933, 10), linkRate: 5, loops: true)
        }
    }

    /// Player_LogicUpdate followed by both Harry animation updates. Turning,
    /// placement and input are fixed amounts per update, so they wait for the
    /// controller poll. The rows run on every tick.
    mutating func advance(
        _ step: CombatStep, captor: Captor, placement: inout Placement, pressed: Bool,
        health: Int, difficulty: CombatDifficulty
    ) -> Outcome {
        guard step.delta > 0, !expired(health: health) else { return Outcome() }
        if entered {
            // An unfinished link goes on from the pose it started with.
            if playback.active && hold != .neck { origin = playback.pose }
            if hold != .neck { playback.link(to: Self.playback(hold, stage, side)) }
            entered = false
        }

        var outcome = Outcome()
        var rate: Int?
        switch stage {
        case .landing:
            land(step, captor: captor, placement: &placement)
        case .held:
            outcome = resist(
                step, captor: captor, placement: &placement, pressed: pressed,
                health: health, difficulty: difficulty)
            if hold == .ground && entered {
                // Player_VariableAnimDurationGet no longer sees a hold state.
                rate = 0
            } else if outlivesHarry && health <= 0 && playback.active {
                rate = fadeRate(delta: step.delta)
            }
        case .released:
            outcome.protects = true
            if hold != .ground {
                outcome.finished = playback.complete
                if outcome.finished { return outcome }
            } else {
                letGo()
            }
        case .rising:
            guard !playback.complete else {
                body.inner = Body.standing.inner
                return Outcome(finished: true)
            }
        }

        playback.advance(delta: step.delta, rate: rate)
        return outcome
    }

    private mutating func enter(_ next: Stage) {
        stage = next
        entered = true
    }

    private mutating func land(_ step: CombatStep, captor: Captor, placement: inout Placement) {
        body.outer = 1024
        body.inner = 0
        if playback.active {
            let distance = -Self.slide[playback.key - playback.clip.keys.lowerBound]
            body.offset = [
                (distance * CombatAngles.sine(placement.yaw)) >> 12,
                (distance * CombatAngles.sine(placement.yaw + 1024)) >> 12,
            ]
        }
        if step.control > 0 { face(captor, &placement) }

        if playback.complete {
            enter(.held)
            fade = Self.fading
        } else if playback.active {
            playback.seek(captor.time - Self.landingLead)
        }

        if step.control > 0 { approach(captor.spot, &placement) }
    }

    private mutating func resist(
        _ step: CombatStep, captor: Captor, placement: inout Placement, pressed: Bool,
        health: Int, difficulty: CombatDifficulty
    ) -> Outcome {
        var outcome = Outcome()
        if hold == .ground {
            body.outer = 0
            body.offset = .zero
        }
        if step.control > 0 {
            approach(captor.spot, &placement)
            face(captor, &placement)
            if pressed && health > 0 { struggle += step.control }
        }

        let threshold = Self.threshold(hold, side, difficulty)
        let gap = placement.point &- captor.point
        let distance = Int(Double(gap.x * gap.x + gap.y * gap.y).squareRoot())
        if distance > hold.reach {
            struggle = threshold
            outcome.stopsCaptor = hold == .ground
        }
        if struggle >= threshold {
            struggle = 0
            outcome.protects = true
            enter(.released)
        }
        return outcome
    }

    private mutating func letGo() {
        fade = 0
        body.offset = .zero
        let key = playback.key - playback.clip.keys.lowerBound
        body.outer = playback.active ? key * Body.standing.outer / Self.releaseKeys : 0
        if playback.complete {
            body.outer = Body.standing.outer
            enter(.rising)
        }
    }

    /// Player_VariableAnimDurationGet runs for the legs, then for the torso.
    /// Each call spends two updates of the timer and returns what is left.
    /// Both halves follow the legs here.
    private mutating func fadeRate(delta: Int) -> Int {
        func call() -> Int {
            fade -= delta
            guard fade >= 0 else { return 0 }
            fade -= delta
            return fade
        }
        let legs = call()
        _ = call()
        return legs
    }

    private func face(_ captor: Captor, _ placement: inout Placement) {
        let goal = (captor.yaw + (side == .front ? 2048 : 0)) & 4095
        let yaw = placement.yaw & 4095
        let error = AimSteering.difference(yaw, goal)
        placement.yaw = abs(error) < Self.turn ? goal : (yaw + error.signum() * Self.turn) & 4095
    }

    private func approach(_ spot: SIMD2<Int>?, _ placement: inout Placement) {
        guard let spot else { return }

        for axis in 0..<2 {
            let error = spot[axis] - placement.point[axis]
            placement.point[axis] += abs(error) <= Self.approach ? error : error.signum() * (Self.approach + 1)
        }
    }
}
