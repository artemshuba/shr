import SHCore
import SH1Assets

/// A shot of Cybil's pistol throws Harry down, player states 45 to 50.
///
/// He falls away from her, lies until he has worked himself free like in a hold, and gets up.
struct PlayerThrow: Sendable {
    enum Stage: Sendable {
        case flies, lies, rises
    }

    /// Harry's inner volume. It gets flat and wide while he lies. Native Q12, up is negative.
    struct Body: Equatable, Sendable {
        static let standing = Body(inner: 942, top: -6553, middle: -4505)
        /// 0.5 m wide, 0.4 m high, and hit at 0.2 m.
        private static let flat = Body(inner: 2048, top: -1638, middle: -819)
        /// How fast it changes, Q12 metres a second.
        private static let growth = 1105, fall = 4915, drop = 3686

        var inner: Int
        /// collision.box.topExtent and offsetY
        var top, middle: Int

        fileprivate mutating func flatten(_ delta: Int) {
            inner = min(inner + (Self.growth * delta) >> 12, Self.flat.inner)
            top = min(top + (Self.fall * delta) >> 12, Self.flat.top)
            middle = min(middle + (Self.drop * delta) >> 12, Self.flat.middle)
        }
    }

    struct Outcome: Equatable {
        /// CharaFlag_Unk4 was written on this update.
        var protects = false
        /// Harry is on his feet again.
        var finished = false
    }

    static let attack = MonsterCybilControl.shot
    /// player.afkTimer. The loop on the floor slows down over it once he is dead, 10 s in Q12.
    private static let fading = 40960

    let side: PlayerPin.Side
    private(set) var stage = Stage.flies
    private(set) var body = Body.standing
    /// g_Player_GrabReleaseInputTimer, time credited to new presses.
    private(set) var struggle = 0
    private(set) var fade = 0
    /// The pose under the current link. Before the first one it is his own.
    private(set) var origin: PoseSample?
    /// Player_ExtraStateSet leaves the old row playing. The next update links.
    private var entered = false

    /// Whether attackReceived is still set. Getting up clears it.
    var holding: Bool { stage != .rises || entered }

    /// The attacker's yaw relative to Harry's. Within a quarter turn the shot came from behind.
    init(heading: Int) {
        side = (1024..<3072).contains(heading & 4095) ? .front : .back
    }

    /// Easy, normal and hard.
    static func threshold(_ difficulty: CombatDifficulty) -> Int {
        switch difficulty {
        case .easy: 1600
        case .normal: 3200
        case .hard: 4800
        }
    }

    /// MAP6_S04 rows 15 to 20 of Harry's table.
    static func playback(_ stage: Stage, _ side: PlayerPin.Side) -> CombatPlayback {
        let front = side == .front
        let (keys, rate): (ClosedRange<Int>, Float) =
            switch stage {
            case .flies: (front ? 974...997 : 998...1021, 20)
            case .lies: (front ? 1022...1033 : 1034...1045, 10)
            case .rises: (front ? 1046...1064 : 1065...1083, 10)
            }
        return CombatPlayback(CombatClip(keys, rate), linkRate: 10, loops: stage == .lies)
    }

    /// Whether the game is over with the next update.
    func isOver(health: Int) -> Bool { stage == .lies && health <= 0 && fade <= 0 }

    /// Player_LogicUpdate followed by Harry's animation. The input counts on the controller poll.
    mutating func advance(
        _ step: CombatStep, playback: inout CombatPlayback, pressed: Bool, health: Int, difficulty: CombatDifficulty
    ) -> Outcome {
        // A shot blends from whatever he was doing. The game over waits for the timer of the update before.
        let ends = isOver(health: health)
        if entered {
            if playback.active { origin = playback.pose }
            if !ends { playback.link(to: Self.playback(stage, side)) }
            entered = false
        }

        var outcome = Outcome(), rate: Int?
        switch stage {
        case .flies:
            if playback.complete {
                enter(.lies)
                fade = Self.fading
            }
        case .lies:
            body.flatten(step.delta)
            guard !ends else { return outcome }

            if step.control > 0 && pressed && health > 0 { struggle += step.control }
            if struggle >= Self.threshold(difficulty) {
                struggle = 0
                outcome.protects = true
                enter(.rises)
                // Player_VariableAnimDurationGet no longer sees him on the floor.
                rate = 0
            } else if health <= 0 && playback.active {
                rate = fadeRate(delta: step.delta)
            }
        case .rises:
            fade = 0
            outcome.protects = true
            outcome.finished = playback.complete
            if outcome.finished { return outcome }
        }

        playback.advance(delta: step.delta, rate: rate)
        return outcome
    }

    private mutating func enter(_ next: Stage) {
        stage = next
        entered = true
    }

    /// Player_VariableAnimDurationGet runs for the legs, then for the torso. Each call spends four updates of the timer
    /// and returns what is left. Both halves follow the legs here.
    private mutating func fadeRate(delta: Int) -> Int {
        func call() -> Int {
            fade -= delta * 2
            guard fade >= 0 else { return 0 }

            fade -= delta * 2
            return fade
        }

        let legs = call()
        _ = call()
        return legs
    }
}
