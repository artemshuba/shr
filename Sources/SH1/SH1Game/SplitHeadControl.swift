import SH1Assets

/// SplitHead_ControlUpdate and SplitHead_AnimUpdate: what the boss is up to, how fast it goes and which key it shows.
///
/// Speeds are Q12 metres a second and accelerations Q12 metres a second squared. Angles have 4096 units a turn.
struct SplitHeadControl: Sendable {
    /// model.controlState. State 8 waits for the scene that opens the fight.
    enum State: Int, Sendable {
        /// Comes near and bites, the head open.
        case bite = 1
        case prowl
        /// Comes near and strikes with the closed head.
        case headbutt
        case roar
        /// Prowls between the bites.
        case stalk
        case die
        /// Steps back from a hit in the open jaws and roars again.
        case retreat
    }

    /// The keys of a stride where it can stop to attack, SplitHead sharedFunc_800D4530. Q12
    private static let strideStart = 175 * 4096, strideEnd = 198 * 4096
    private static let lastStride = 201 * 4096
    /// Keys a second for each metre a second.
    private static let keysPerMetre = 38092
    /// Keys a second of a stride that hurries to its end, and of one that is no slower than this.
    private static let hurry = 24 * 4096, leastStride = 12 * 4096
    /// What a turn on the spot does to the legs, before and after the head opens.
    private static let prowlTurn = 8 * 4096, stalkTurn = 10 * 4096
    /// How far the body bends into a turn, and how fast.
    private static let largestBend = 192, bendRate = 160
    /// sharedData_800D5880, the length of the first roar and of the others. Q12 seconds
    private static let firstRoar = 26214, laterRoar = 15564

    var state = State.prowl
    var playback: EnemyPlayback<SplitHeadMotion>
    var yaw: Int
    var speed = 0
    /// SplitHeadFlag_2, on which side of Harry it looks for a way first.
    var looksLeft = false
    /// SplitHeadFlag_3. It ends its stride before the next move.
    var endsStride = false
    /// SplitHeadFlag_5. The legs went forward last.
    var stridesForward = false
    /// SplitHeadFlag_6. The open jaws were hit.
    var isShaken = false
    /// SplitHeadFlag_7 and 8, which voice it wants.
    var wantsGrunt = false, wantsCall = true
    /// SplitHeadFlag_1. Harry is in the jaws.
    var hasHarry = false
    /// EventFlag_131. The last cry has been heard.
    var hasCried = false
    /// timer_F2 since the last look around, angle_F0 where it wants to go.
    var lookTimer = 0, way = 0
    /// timer_F4 and the length of the roar.
    var roarTimer = 0, roarLength = Self.firstRoar
    /// sharedData_800D5A8C, how long it has stood after a headbutt.
    var restTimer = 0
    /// g_SplitHead_MovementAnimDuration, Q12 keys a second of the legs. The steps sound by it.
    private(set) var strideRate = 0
    /// field_EE, how far the body bends into a turn.
    private(set) var bend = 0
    /// What the last update asks to hear.
    var cries = [SplitHeadCry]()
    private var meter = PollMeter()
    /// The key of the last update.
    private var lastTime = Self.lastStride
    /// angle_EC
    private var lastYaw: Int

    /// The event before the fight leaves it in SplitHead_Control_8, which starts the first stride at once.
    init(yaw: Int, tracks: EnemyTracks<SplitHeadMotion>) {
        self.yaw = yaw
        lastYaw = yaw
        playback = EnemyPlayback(.stand, tracks: tracks)
        playback.link(.walk)
    }

    /// Whether the renderer shows the open head. WorldGfx_SplitHeadMeshSwap
    var isOpen: Bool {
        switch playback.motion {
        case .roar, .bite, .dieOpen, .lieOpen, .swallow: true
        case .stagger, .die: !playback.active
        case .headbutt, .retreat, .stand, .walk, .lie: false
        }
    }

    // MARK: - Update order

    /// - Parameter isClear: Whether the street leaves the way free, from a yaw and a distance.
    mutating func act(
        _ view: SplitHeadView, at position: SIMD3<Int>, isClear: @escaping (_ yaw: Int, _ distance: Int) -> Bool,
        random: inout CombatRandom
    ) {
        meter.advance(view.step)
        endsStride = false
        cries.removeAll(keepingCapacity: true)
        let scene = Scene(
            delta: view.step.delta, poll: view.poll, harry: EnemyBearing(view.player &- position, yaw: yaw),
            isClear: isClear)
        switch state {
        case .bite: approachToBite(scene, random: &random)
        case .prowl: prowl(scene, random: &random)
        case .headbutt: approachToButt(scene, random: &random)
        case .roar: roar(scene)
        case .stalk: stalk(scene, random: &random)
        case .die: die(scene)
        case .retreat: retreat(scene)
        }

        if playback.motion == .walk { lastTime = playback.active ? playback.time : Self.lastStride }
    }

    /// The playback half of SplitHead_AnimUpdate.
    mutating func animate(delta: Int, difficulty: CombatDifficulty, tracks: EnemyTracks<SplitHeadMotion>) {
        yaw = GroanerMovement.signed(yaw)
        let track = tracks[playback.motion]
        let rate =
            switch playback.motion {
            case _ where !playback.active: track.link
            case .walk, .retreat: updateStride()
            case .bite: Self.biteRate(difficulty)
            case .roar, .headbutt, .stagger, .die, .dieOpen, .stand, .lie, .lieOpen, .swallow: track.rate
            }
        playback.tick(delta: delta, rate: rate, keys: track.keys, following: track.next)
        bendBody()
        lastYaw = yaw
    }

    private static func biteRate(_ difficulty: CombatDifficulty) -> Int {
        switch difficulty {
        case .easy: 8 * 4096
        case .normal: 12 * 4096
        case .hard: 16 * 4096
        }
    }

    /// Keys a second for the legs. A turn on the spot moves them too.
    private mutating func updateStride() -> Int {
        let pace = (speed * Self.keysPerMetre) >> 12
        switch state {
        case .prowl, .retreat: strideRate = turning(pace, least: Self.prowlTurn)
        case .stalk: strideRate = turning(pace, least: Self.stalkTurn)
        case .bite, .headbutt:
            if endsStride {
                strideRate = stridesForward ? Self.hurry : -Self.hurry
            } else {
                strideRate = max(pace, Self.leastStride)
                if speed != 0 { stridesForward = speed > 0 }
            }
        case .roar:
            if endsStride {
                strideRate = (188...202).contains(playback.frame) ? Self.hurry : -Self.hurry
            } else {
                strideRate = max(pace, Self.leastStride)
            }
        case .die: strideRate = stridesForward ? max(pace, Self.leastStride) : min(pace, -Self.leastStride)
        }
        return strideRate
    }

    private func turning(_ pace: Int, least: Int) -> Int {
        guard yaw != lastYaw else { return pace }

        return speed >= 0 ? max(pace, least) : min(pace, -least)
    }

    /// The body leans into a turn while it walks and straightens otherwise.
    private mutating func bendBody() {
        let step = meter.amount(Self.bendRate)
        if playback.motion == .walk && playback.active && yaw != lastYaw {
            let bendsBack = (yaw > lastYaw) == (speed >= 0)
            bend = bendsBack ? max(bend - step, -Self.largestBend) : min(bend + step, Self.largestBend)
        } else {
            bend = bend > 0 ? max(bend - step, 0) : min(bend + step, 0)
        }
    }

    // MARK: - Steps shared by the states

    /// What one state reads.
    struct Scene {
        let delta: Int
        let poll: Bool
        /// Harry from where it stands and looks at the start of the update.
        let harry: EnemyBearing
        let isClear: (_ yaw: Int, _ distance: Int) -> Bool
    }

    /// Whether the stride has just passed its end, so the next move can begin.
    var completesStride: Bool {
        let time = playback.time
        if (0..<Self.strideStart).contains(lastTime) { return time > Self.strideEnd }

        return (lastTime < 0 || lastTime > Self.strideEnd) && time < Self.strideStart
    }

    /// Chara_MoveSpeedUpdate
    mutating func accelerate(_ rate: Int, to limit: Int, _ scene: Scene) {
        let change = (scene.delta * rate) >> 12
        speed = speed > limit ? max(limit, speed - change) : min(limit, speed + change)
    }

    mutating func turn(to heading: Int, by turn: Int, pace: SplitHeadPace, _ scene: Scene) {
        if abs(turn) > pace.threshold(scene.delta) {
            let change = meter.amount(pace.rate)
            yaw += turn > 0 ? change : -change
        } else {
            yaw = heading
        }
    }

    mutating func turnToHarry(_ pace: SplitHeadPace, _ scene: Scene) {
        turn(to: scene.harry.heading, by: scene.harry.turn, pace: pace, scene)
    }

    /// The roar gets louder in its first sixth and quieter in the last one. Returns whether it is over.
    mutating func growRoar(_ scene: Scene) -> Bool {
        let sixth = roarLength / 6
        let volume =
            if roarTimer < sixth {
                (roarTimer << 7) / sixth
            } else if roarTimer > (roarLength * 5) / 6 {
                ((roarLength - roarTimer) << 7) / sixth
            } else {
                128
            }
        cries.append(.roar(volume: max(0, volume)))
        guard roarTimer > roarLength else {
            roarTimer += scene.delta
            return false
        }

        roarLength = Self.laterRoar
        roarTimer = 0
        return true
    }
}
