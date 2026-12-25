import SH1Assets

/// The boss of the merry-go-round, MonsterCybil_Update with func_800E636C.
///
/// Cybil under the parasite. She shoots at Harry with her pistol, hits him with it and rides a horse when he does not
/// see her. After ten shots or half of her health she throws the pistol away, the merry-go-round begins to turn fast,
/// and she strangles him.
struct MonsterCybil: Sendable {
    typealias Vector = SIMD3<Int>

    /// func_800E2724, where she waits: 24 m east, 102 m north, looking 157.5° from there.
    private static let start = SIMD3(98304, 0, 417_792), startYaw = 1792
    /// func_800E2950, where she looks at the empty pistol.
    private static let stage = SIMD2(73728, 393_216), stageYaw = 1536
    /// The joints of her right hand, of the arm that aims and of the chest.
    static let hand = 10
    private static let arm = 8, chest = 1
    /// Where the chest is while she falls off the horse, native Q8.
    private static let fallenChest = SIMD3(0, -224, -136)
    /// Harry aims at 1.05 m, collision.box.offsetY. The radius that weapons hit is 0.23 m.
    private static let middle = 4300, radius = 942
    /// She raises the arm by so much in 1/30 s, TIMESTEP_30_FPS.
    private static let armStep = 32, frame = 136
    /// A horse is looked at by a box of 1 m to all sides and 2 m up.
    private static let horseBox = (width: 4096, height: 8192)

    let assets: MonsterCybilAssets
    private(set) var control: MonsterCybilControl
    private(set) var ride = MerryGoRound()
    private(set) var pose: EnemyPose
    /// What the merry-go-round has asked for on this update. Its part of the update comes before hers.
    private(set) var rideEvents = [MonsterCybilEvent]()
    /// What she turned by on the last frame of the original, the time since then and the time that it stands for.
    private var turn = 0, turnTime = 0, turnSpan = 0

    var positionQ12: Vector { control.position }
    var position: SIMD3<Float> { CombatSpace.world(positionQ12) }
    /// Everything that has happened on the last update.
    var events: [MonsterCybilEvent] { rideEvents + control.events }

    init(assets: MonsterCybilAssets) {
        self.assets = assets
        control = MonsterCybilControl(at: Self.start, yaw: Self.startYaw, assets: assets)
        pose = Self.pose(control, yaw: Self.startYaw)
    }

    /// func_800D99E4 and func_800DB4CC, after the angles have changed.
    private static func pose(_ control: MonsterCybilControl, yaw: Int) -> EnemyPose {
        let upper = control.upper, isFlinching = upper.plays(.flinch)
        let hangs =
            switch upper.act {
            case .flinch, .dismount: control.isRiding || control.lower.act == .dismount && isFlinching
            default: false
            }
        let turns: [EnemyPose.Turn] =
            switch upper.act {
            case .aim, .shoot, .lower: [.init(raising: arm, by: control.arm - MonsterCybilControl.level)]
            case .strangle: [.init(joint: chest, yaw: -control.lean, axes: .joint)]
            default: []
            }
        return EnemyPose(
            model: control.assets.model, sample: control.lower.playback.sample, position: control.position, yaw: yaw,
            torso: .init(sample: upper.playback.sample, place: hangs ? fallenChest : nil), turns: turns)
    }

    mutating func hit(_ amount: Int) { control.damage += amount }

    // MARK: - Scenes

    /// func_800E2950. The scene shows how she throws the pistol away.
    mutating func beginDisarming() { control.stage(.disarms, at: Self.stage, yaw: Self.stageYaw) }

    /// CharaAnimCmd_AnimLock. The scene makes her legs wait.
    mutating func freeze(_ isFrozen: Bool) { control.isFrozen = isFrozen }

    /// EventFlag_445. The scene is over.
    mutating func beginLastPhase() { control.mayFight = true }

    /// The scene of her death finds her on the floor of the merry-go-round, which stands still.
    mutating func lie(at place: SIMD2<Int>, yaw: Int) {
        control.stage(.lies, at: place, yaw: yaw)
        ride.reset()
    }

    /// The first step of `func_800E3244`. The merry-go-round stands still at once.
    mutating func surrender() {
        control.surrender()
        ride.reset()
    }

    /// What the scene of her rescue has her do next, where she is.
    mutating func act(_ phase: MonsterCybilControl.Phase) {
        control.stage(phase, at: [positionQ12.x, positionQ12.z], yaw: control.yaw)
    }

    /// The track of the scene has her.
    mutating func place(at place: SIMD2<Int>, yaw: Int) { control.place(at: place, yaw: yaw) }

    /// The functions of the map have shown how she throws the pistol away.
    mutating func resume(at place: SIMD2<Int>, yaw: Int) {
        control.stage(.disarms, at: place, yaw: yaw)
        control.mayFight = true
    }

    /// The merry-go-round stands as the scene has left it.
    mutating func align(to angle: Int) { ride.align(to: angle) }

    // MARK: - Update order

    mutating func advance(_ view: MonsterCybilView, random: inout CombatRandom) {
        rideEvents = ride.advance(view.step, drive: drive, harrySpeed: view.harry.speed)
        if isHorseOnScreen(view) { control.horseHeight = ride.height(ofHorse: control.horse) }

        control.events = []
        if view.poll { think(view, random: &random) }
        control.ride(view.step)
        control.move(view, cylinder: cylinder)
        control.animate(view.step.delta)
        raiseArm(view)

        turnTime += view.step.delta
        pose = Self.pose(control, yaw: shownYaw)
    }

    private var drive: MerryGoRound.Drive {
        control.phase == .hands
            ? (control.health > 0 ? .races : .runsDown) : control.isRiding ? .turns : .stops
    }

    private func isHorseOnScreen(_ view: MonsterCybilView) -> Bool {
        guard assets.horses.indices.contains(control.horse) else { return false }

        let place = assets.horses[control.horse].place, center = MerryGoRound.center, box = Self.horseBox
        let foot = SIMD3(place.x + center.x, 0, place.y + center.y)
        return view.isOnScreen(foot &- [box.width, box.height, box.width], foot &+ [box.width, 0, box.width])
    }

    private mutating func think(_ view: MonsterCybilView, random: inout CombatRandom) {
        let place = control.position, yaw = control.yaw
        control.think(view, grip: pose.joint(Self.hand), random: &random)

        // A jump to another place has no turn to show.
        let hasJumped = control.isRiding || control.position.x != place.x || control.position.z != place.z
        turn = hasJumped ? 0 : control.yaw - yaw
        turnTime = 0
        turnSpan = view.step.control
    }

    /// She turns once in a frame of the original. The steps in between share the turn.
    private var shownYaw: Int {
        guard turnTime < turnSpan else { return control.yaw }

        return control.yaw - turn + turn * turnTime / turnSpan
    }

    /// func_800DB4CC. She aims by lifting the whole arm. It goes up by steps, but down at once.
    private mutating func raiseArm(_ view: MonsterCybilView) {
        let step = Self.armStep * view.step.delta / Self.frame, level = MonsterCybilControl.level
        switch control.upper.act {
        case .aim, .shoot:
            let harry = view.harry, hand = control.hand
            let x = (harry.position.x - hand.x) >> 4, z = (harry.position.z - hand.z) >> 4
            let angle = CombatAngles.angle(
                CombatRoot.whole(x * x + z * z), (harry.position.y + harry.middle - hand.y) >> 4)
            control.arm = angle + step < control.arm ? control.arm - step : angle
        case .lower:
            let error = control.arm - level, half = step >> 1
            control.arm = error > half ? control.arm - step : error >= -half ? level : control.arm + half
        default: break
        }
    }

    // MARK: - Collision

    /// The volume that weapons hit. On a horse it is behind her.
    var body: BodyVolume {
        let p = positionQ12, foot = -GroanerMovement.metres(p.y)
        return BodyVolume(
            center: CombatSpace.world(p &+ [control.offset.x, -Self.middle, control.offset.y]), bottom: foot,
            top: foot + GroanerMovement.metres(MonsterCybilControl.height), radius: GroanerMovement.metres(Self.radius),
            baseY: foot)
    }

    var cylinder: ActorCylinder {
        let position = position
        return ActorCylinder(
            point: [position.x, position.z], bottom: position.y,
            top: position.y + GroanerMovement.metres(MonsterCybilControl.height),
            radius: GroanerMovement.metres(control.radius),
            inner: body)
    }
}
