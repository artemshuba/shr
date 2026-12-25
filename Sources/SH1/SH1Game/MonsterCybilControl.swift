import Foundation
import SH1Assets

/// MonsterCybil_Update without the carousel: what Cybil is up to, how she takes hits and when she attacks.
///
/// The original decides once per frame, and turns and counts by whole frames too. Only the animations, her way and her
/// arm go on in between. Times are Q12 seconds, places native Q12, angles 4096 units a turn.
struct MonsterCybilControl: Sendable {
    /// controlState, without the scenes before the fight.
    enum Phase: Int, Sendable {
        /// func_800D9AB4. She shoots, hits with the pistol and rides.
        case gun
        /// func_800DA9C8. She strangles Harry and hits him with her hands.
        case hands
        /// The scene in between has not begun.
        case waits = 3
        /// She throws the pistol away.
        case disarms
        /// The parasite leaves her.
        case suffers
        /// She falls down.
        case collapses
        /// She lies on the floor.
        case lies
        /// The liquid hits her.
        case recoils
        /// She lies on the floor and breathes.
        case rests = 12
    }

    /// field_116: where she goes when it is not to Harry.
    enum Detour: Int, Sendable {
        case none
        /// Around the merry-go-round.
        case strolls
        /// Away from a wall.
        case turnsRight, turnsLeft
    }

    /// A strike and the grab reach Harry within 0.8 m.
    static let near = 3276
    /// She stops looking at him within 0.6 m.
    static let tooNear = 2457
    /// The angle of an arm that points straight ahead.
    static let level = 1024
    /// Q8(1/4)
    static let volume = 64
    /// Q12_ANGLE(11.25), how far she turns to Harry on a frame. A smaller angle takes no longer.
    static let turnStep = 128
    static let shotCount = 10
    /// The keys of the hold are so much further in Harry's animation than in hers.
    private static let gripLead = 832 << 12
    /// collision.box.topExtent, 1.6 m.
    static let height = 6553
    /// g_Items_WeaponAttackInfos 63 to 66.
    static let shot = MeleeSweep.Attack(
        63, 1...3, damage: 60, blood: 3, shock: 1024, range: 0...61440, size: .zero)
    static let fullHealth = 4000 * 4096
    /// She slows down by so much on a frame after a hit.
    private static let flinchSpeed = 6144, flinchBrake = 1638

    /// So much damage at once makes her flinch. She gets over 15 points in a second.
    private static let shock = 800 * 4096, recovery = 15
    /// How far she looks for a wall, 0.3 m. She turns away from it by 90° and goes on until 135°.
    private static let wallReach = 1228, wallTurn = 1024, wallTime = 1536
    /// What a turn from a wall has in 1/30 s, 11.25° / 4. TIMESTEP_30_FPS
    private static let wallStep = 32, frame = 136
    /// How long she strolls, 5 s, and how far she turns on a frame.
    private static let strollTime = 20480, strollStep = 64
    /// She sits 0.45 m over the middle of the horse.
    private static let saddle = 1843
    /// The last keys of the fall from it, which runs backward, that are fast and slow.
    private static let fallKeys = (fast: 3, slow: 6)
    /// How far her shot can miss, 4096 units a turn. A target helps her too, but not in the dark.
    private static let spread = 9, darkSpread = 89
    /// The keys of her steps, and how loud they are. Q8(1/2)
    private static let steps = (late: 16, early: 5), stepVolume = 128
    /// The keys of the sounds of the pistol: she cocks it, shoots, and it falls down.
    private static let cockKey = 29, shotKey = 38, dropKey = 69
    /// The key when her hand is empty, and the last one of that motion.
    private static let emptyKey = 66, disarmEnd = 72
    /// The keys that Cybil cries out at when the parasite leaves her, and the one that ends the first cry.
    private static let painKeys = 289..<312, reliefKey = 313
    /// The last key of her fall.
    private static let fallEnd = 343
    /// How far the box that she shows on the screen goes: 0.5 m to all sides, 1.7 m up and 0.1 m down.
    private static let figure = (low: SIMD3(2048, 6963, 2048), high: SIMD3(2048, 409, 2048))

    let assets: MonsterCybilAssets
    private(set) var phase = Phase.gun
    var lower, upper: MonsterCybilHalf
    var position: SIMD3<Int>
    /// It is not limited to one turn, like in the original.
    var yaw: Int
    /// The way she goes, a turn from where she looks. field_122
    var way = 0
    var speed = 0
    /// collision.shapeOffsets.box, X and Z.
    var offset = SIMD2<Int>.zero
    /// model.collision.cylinder.outerRadius
    private(set) var radius = 0
    private(set) var health = Self.fullHealth
    /// field_116
    var detour = Detour.none
    /// field_106. Frames since she did something, or how far she has turned away from a wall.
    var count = 0
    /// field_10C
    var detourTime = 0
    /// field_108, how long she has been on the screen.
    var seenTime = 0
    /// field_120
    private(set) var isSeen = false
    /// field_2C, the time in the current act.
    var time = 0
    /// field_104
    var shotsLeft = Self.shotCount
    /// field_114, how often she has shot without lowering the pistol. field_115, whether a shot has hit.
    var burst = 0, hasHit = false
    /// D_800EBB48 and D_800EBB4A, random parts of a second before she shoots.
    var aimPause = 0, shotPause = 0
    /// field_FE, or -1 when she found none.
    var horse = 0
    /// field_100, how high that horse is.
    var horseHeight = 0
    /// Where her part of the hold was last by Harry's animation, Q12 keys.
    private(set) var gripTime = 0
    /// field_11A, the angle of the arm with the pistol from straight up.
    var arm = Self.level
    /// field_118, how she leans while she strangles him.
    var lean = 0
    /// D_800ED570, her right hand after the last update.
    var hand = SIMD3<Int>.zero
    /// sharedData_800D16E4_2_s01. The sound of the act has been heard.
    var hasSounded = false
    /// attack.hitCheckTime. A frame without a shot forgets it.
    private var checked: Int?
    /// Whether the pistol is in her hand, and whether it ever was.
    private(set) var isArmed = false, hasDrawn = false
    private(set) var distance = 0
    var events = [MonsterCybilEvent]()
    /// Harry has been hit on this update or still reels from something.
    private(set) var isHarryStruck = false
    /// EventFlag_444. The scene in between may begin.
    private(set) var isDone = false
    /// EventFlag_445. That scene is over.
    var mayFight = false
    /// AnimFlag_Unlocked is clear, so that her legs stand still.
    var isFrozen = false
    /// What hits have done since the last look, and what of that she still feels.
    var damage = 0
    private var pain = 0
    /// PlayerFlag bits 4 and 5.
    private var hasStepped = (late: false, early: false)
    private var hasDropped = false, hasCried = false

    init(at position: SIMD3<Int>, yaw: Int, assets: MonsterCybilAssets) {
        self.assets = assets
        self.position = position
        self.yaw = yaw
        lower = MonsterCybilHalf(tracks: assets.tracks)
        upper = lower
    }

    var isRiding: Bool { lower.act == .ride }

    mutating func turn(to act: MonsterCybilAct) {
        lower.turn(to: act)
        upper.turn(to: act)
    }

    /// The first phase ends when she has no shots left, or half of her health.
    mutating func endGunPhase() {
        isDone = true
        phase = .waits
        lower.turn(to: lower.act)
        upper.turn(to: upper.act)
    }

    /// A scene puts her somewhere for what she does next.
    mutating func stage(_ phase: Phase, at position: SIMD2<Int>, yaw: Int) {
        self.phase = phase
        self.position.x = position.x
        self.position.z = position.y
        self.yaw = yaw
        time = 0
        speed = 0
        pain = 0
        lower.turn(to: lower.act)
        upper.turn(to: upper.act)
    }

    /// Chara_MovementReset. The liquid has beaten the parasite, and she has no health for anybody to hit.
    mutating func surrender() {
        health = -1
        speed = 0
    }

    /// The track of a scene has her.
    mutating func place(at position: SIMD2<Int>, yaw: Int) {
        self.position = [position.x, 0, position.y]
        self.yaw = yaw
    }

    // MARK: - A frame of the original

    /// func_800D8B14 and func_800D8D7C.
    ///
    /// - Parameter grip: The joint of her right hand in the last pose.
    mutating func think(_ view: MonsterCybilView, grip: SIMD3<Int>, random: inout CombatRandom) {
        isHarryStruck = view.harry.isStruck
        if let grip = view.harry.grip { gripTime = grip.time - Self.gripLead }
        take(view)
        distance = Self.length(view.harry.position &- position)
        isSeen = isOnScreen(position, view)
        seenTime = isSeen ? seenTime + view.step.control : 0
        count += 1

        let shoots = upper.act == .shoot
        switch phase {
        case .gun: fightWithGun(view, grip: grip, random: &random)
        case .hands: fightWithHands(view, grip: grip, random: &random)
        case .waits: break
        case .disarms: disarm()
        case .suffers: begin(.suffer)
        case .collapses: collapse()
        case .lies: begin(.lie)
        case .recoils: begin(.recoil)
        case .rests: begin(.rest)
        }
        if !shoots { lowerGuard() }
        sound(random: &random)
    }

    /// func_800D8B14
    private mutating func take(_ view: MonsterCybilView) {
        pain = max(pain - (pain == 0 ? 0 : view.step.control * Self.recovery), 0)
        guard !view.harry.isDead, phase == .gun || phase == .hands else { return }

        let hurt = upper.act == .flinch || upper.act == .dismount ? 0 : upper.act == .ride ? damage : damage >> 1
        damage = 0
        guard hurt != 0 else { return }

        pain += hurt
        health -= hurt
        let away = position &- view.harry.position
        way = Self.shortest(from: yaw, to: CombatAngles.angle(away.x >> 4, away.z >> 4) & 4095)
        detour = .none
        detourTime = 0
        guard health > 0 else { return }

        if pain >= Self.shock && !isRiding { lower.turn(to: .flinch) }
        if pain >= Self.shock || upper.act == .ride {
            upper.turn(to: .flinch)
            pain = 0
        }
    }

    /// A scene has her whole body play one motion from its first key.
    private mutating func begin(_ motion: MonsterCybilMotion) {
        let start = assets.tracks[motion].keys.lowerBound << 12
        lower.begin(motion, time: start)
        upper.begin(motion, time: start)
    }

    private mutating func collapse() {
        lower.begin(.collapse)
        upper.begin(.collapse)
        guard lower.key == Self.fallEnd else { return }

        phase = .rests
        lower.turn(to: lower.act)
        upper.turn(to: upper.act)
    }

    private mutating func disarm() {
        arm = Self.level
        begin(.disarm)
        holdPistol(lower.key < Self.emptyKey)
        speed = 0
        guard mayFight else { return }

        phase = .hands
        turn(to: .walk)
    }

    /// The scene has seen all of the motion.
    var hasDisarmed: Bool { lower.plays(.disarm) && lower.key == Self.disarmEnd }

    /// The rest of func_800D8D7C. The generator runs for the pitch of the steps even if none is heard.
    private mutating func sound(random: inout CombatRandom) {
        let pitch = random.rand16(.pitch) % 8 - 4
        _ = random.rand16(.pitch)

        if phase == .disarms, lower.plays(.disarm) {
            if lower.key >= Self.dropKey, !hasDropped {
                hasDropped = true
                play(.pistolDrop)
            }
        }
        if phase == .suffers { cry() }
        if lower.act == .walk && lower.plays(.walk) && walks(lower.key) {
            events.append(.step(at: position, pitch: pitch))
        }

        let cues: (key: Int, cue: CombatCue)? =
            switch upper.act {
            case .aim: (Self.cockKey, .pistolCock)
            case .shoot: (Self.shotKey, .cybilShot)
            default: nil
            }
        guard let (key, cue) = cues else { return }

        if upper.playback.active && upper.key >= key && !hasSounded {
            play(cue)
            hasSounded = true
        } else if upper.key < key {
            hasSounded = false
        }
    }

    /// Npc_SfxPlay with one flag for both sounds.
    private mutating func cry() {
        guard lower.plays(.suffer) else { return }

        let isFirst = lower.key < Self.painKeys.upperBound
        guard lower.key >= (isFirst ? Self.painKeys.lowerBound : Self.reliefKey) else {
            hasCried = false
            return
        }

        if !hasCried {
            hasCried = true
            play(isFirst ? .cybilPain : .cybilRelief)
        }
    }

    /// Npc_FootstepSoundPlay
    private mutating func walks(_ key: Int) -> Bool {
        if key >= Self.steps.late {
            if !hasStepped.late {
                hasStepped.late = true
                return true
            }
        } else {
            hasStepped.late = false
        }
        if key >= Self.steps.early {
            if !hasStepped.early {
                hasStepped.early = true
                return true
            }
        } else {
            hasStepped.early = false
        }
        return false
    }

    mutating func play(_ cue: CombatCue) { events.append(.play(cue, at: position, volume: Self.volume)) }

    mutating func holdPistol(_ holds: Bool) {
        isArmed = holds
        hasDrawn = hasDrawn || holds
    }

    // MARK: - What both phases share

    /// func_800D87B0 and func_800D8848
    mutating func flinchLegs() {
        speed = max(speed - Self.flinchBrake, 0)
        if lower.begin() { speed = Self.flinchSpeed }
        if lower.key == assets.tracks[.flinch].keys.upperBound {
            lower.turn(to: .walk)
            way = 0
        }
    }

    mutating func flinchTorso() {
        upper.begin()
        if upper.key == assets.tracks[.flinch].keys.upperBound { upper.turn(to: .walk) }
    }

    /// How fast the walk goes at its key, once its blend is over.
    mutating func stride() {
        speed = lower.plays(.walk) && assets.strides.indices.contains(lower.key) ? assets.strides[lower.key] : 0
    }

    /// The legs lead the walk of the upper half.
    mutating func followLegs() {
        if upper.plays(.walk) { upper.playback.follow(lower.playback) }
    }

    /// func_800DB748
    mutating func face(_ point: SIMD3<Int>) {
        let goal = bearing(to: point), turn = Self.shortest(from: yaw, to: goal)
        yaw = abs(turn) < Self.turnStep ? goal : yaw + (turn > 0 ? Self.turnStep : -Self.turnStep)
    }

    /// func_800DC018. She turns away from a wall right in front of her.
    mutating func avoidWalls(_ view: MonsterCybilView, random: inout CombatRandom) {
        guard detour == .turnsRight || detour == .turnsLeft else {
            let ahead = SIMD3(
                (CombatAngles.sine(yaw) * Self.wallReach) >> 12, 0,
                (CombatAngles.sine(yaw + 1024) * Self.wallReach) >> 12)
            if view.isBlocked(position, ahead) {
                detour = random.rand16(.steering) % 2 == 0 ? .turnsRight : .turnsLeft
                count = 0
            }
            return
        }

        let step = Self.wallStep * view.step.control / Self.frame, side = detour == .turnsRight ? 1 : -1
        let turned = min(count * side + step, Self.wallTime)
        count = max(turned, 0) * side
        if turned < Self.wallTurn { yaw += step * side }
        if turned == Self.wallTime {
            count = 0
            detour = .none
        }
    }

    /// func_800DBE5C. She walks around the merry-go-round for a while and sways.
    mutating func stroll(_ view: MonsterCybilView, random: inout CombatRandom) {
        let side = (random.rand16(.steering) & 1) * 2048 - (phase == .hands ? 1024 : 512)
        let goal = (side + Self.angle(position, from: MerryGoRound.center)) & 4095
        if lower.plays(.walk) && assets.strolls.indices.contains(lower.key) { speed = assets.strolls[lower.key] }

        let turn = Self.shortest(from: yaw, to: goal)
        yaw = abs(turn) < Self.strollStep ? goal : yaw + (turn > 0 ? Self.strollStep : -Self.strollStep)
        yaw += random.rand16(.steering) % Self.turnStep - Self.strollStep
        detourTime += view.step.control
        if detourTime > Self.strollTime {
            detour = .none
            detourTime = 0
        }
    }

    /// func_800DBA48. Out of sight she comes back on the ring around the middle that is nearest to Harry's.
    mutating func reappear(_ view: MonsterCybilView) {
        let harry = view.harry.position, center = MerryGoRound.center
        let away = Self.length(harry &- SIMD3(center.x, 0, center.y))
        let ring = assets.rings[away > 26624 ? 0 : away > 13107 ? 1 : 2].map {
            SIMD3(center.x + $0.x, 0, center.y + $0.y)
        }
        let farthest = 20 * 4096

        // The original keeps the distance of the last point that it looks at, even if that is not the one it takes.
        var last = farthest, choice: SIMD3<Int>?
        for point in ring where !isOnScreen(point, view) {
            last = Self.length(harry &- point)
            if last < farthest { choice = point }
        }
        guard let choice, last < distance else { return }

        position.x = choice.x
        position.z = choice.z
        face(harry)
    }

    /// Hits Harry with her right hand, with the pistol in it or without.
    mutating func strikeOut(
        _ attack: MeleeSweep.Attack, _ view: MonsterCybilView, grip: SIMD3<Int>, random: inout CombatRandom
    ) {
        face(view.harry.position)
        hand = grip
        upper.begin()
        let hits =
            Self.strikeKeys.contains(upper.key) ? strike(attack, view, random: &random) : isHarryStruck
        guard hits else { return }

        events.append(.shove)
        if !hasSounded { play(.cybilStrike) }
        hasSounded = true
        detour = .strolls
    }

    /// Combat_AttackPerform with one of her hands. A strike has no memory: each frame of its window can hit again.
    ///
    /// - Returns: Whether an attack has Harry, this one or another.
    mutating func strike(
        _ attack: MeleeSweep.Attack, _ view: MonsterCybilView, random: inout CombatRandom
    ) -> Bool {
        if !view.harry.isDead, let time = attackTime, time >= attack.window.lowerBound << 12,
            let impact = view.strike(attack, hand, yaw, position &- SIMD3(0, Self.height, 0)),
            let contact = impact.contacts.first
        {
            hurt(
                attack, damage: random.damageQ12(attack.damage), push: CombatSpace.native(impact.impulse),
                at: CombatSpace.native(contact.point))
        }
        return isHarryStruck
    }

    /// Combat_AttackPerform with the pistol. It goes off on every frame of the window that is not behind the last one.
    mutating func shoot(_ view: MonsterCybilView, random: inout CombatRandom) {
        let attack = Self.shot
        guard let time = attackTime else {
            checked = nil
            return
        }

        let start = attack.window.lowerBound << 12, end = attack.window.upperBound << 12
        let last = min(max(checked ?? 0, start), end), now = min(time, end)
        checked = last
        guard time >= start else { return }

        let radius = view.isDark ? Self.darkSpread : view.isAimedAt ? 0 : Self.spread
        let error = (radius * random.randomQ12(.spread)) >> 12
        guard now >= last else { return }

        checked = now
        let offset = (error * random.randomQ12(.radius)) >> 12, turn = random.randomQ12(.angle) - 2048
        let direction = GunRay(origin: .zero, yaw: yaw, pitch: arm).directionQ12(radius: offset, ring: turn)
        let way = (direction &* attack.range.upperBound) &>> 12
        guard case .harry(let point)? = view.trace(hand, way) else { return }

        let length = CombatRoot.q12(((way &* way) &>> 12).wrappedSum())
        let push = (((way &* (4096 * 4096 / length)) &>> 12) &* attack.shock) &>> 12
        hurt(attack, damage: random.damageQ12(attack.damage), push: push, at: point)
    }

    /// Combat_AttackCleanup
    mutating func lowerGuard() { checked = nil }

    private mutating func hurt(_ attack: MeleeSweep.Attack, damage: Int, push: SIMD3<Int>, at point: SIMD3<Int>) {
        isHarryStruck = true
        events.append(.hit(.init(attack: attack, damage: damage, push: push, point: point)))
    }

    /// The original measures all of her attacks by the motion of the legs, Q12 keys. Nil while that blends.
    private var attackTime: Int? {
        let playback = lower.playback
        return playback.active ? playback.time - assets.tracks[playback.motion].keys.lowerBound << 12 : nil
    }

    // MARK: - Steps between two frames

    /// Between two frames she goes on with her horse, or down from it.
    mutating func ride(_ step: CombatStep) {
        guard step.control == 0 && !lower.isNew else { return }

        switch lower.act {
        case .ride: mount()
        case .dismount: fall(step)
        default: break
        }
    }

    mutating func mount() {
        let seat = assets.horses[horse].seat, center = MerryGoRound.center
        position = [seat.x + center.x, horseHeight - Self.saddle, seat.y + center.y]
    }

    mutating func fall(_ step: CombatStep) {
        switch lower.key - assets.tracks[.dismount].keys.lowerBound {
        case ...Self.fallKeys.fast: position.y += step.gravityQ12 >> 2
        case ...Self.fallKeys.slow: position.y += step.gravityQ12 >> 4
        default: position.y = horseHeight - Self.saddle
        }
        position.y = min(position.y, 0)
    }

    /// func_800D9790
    mutating func move(_ view: MonsterCybilView, cylinder: ActorCylinder) {
        let delta = view.step.delta, heading = (way + yaw) & 4095
        let stride = EnemyStride.offset(speed: speed, delta: delta, along: heading)
        guard !isRiding else {
            radius = 0
            position &+= [stride.x, 0, stride.y]
            return
        }

        if lower.act == .dismount {
            if lower.playback.active {
                radius = Self.wallReach - (lower.key - assets.tracks[.dismount].keys.lowerBound) * 12288 / 100
            }
        } else {
            radius = Self.wallReach
            offset = .zero
        }
        let rest = view.move(cylinder, position, [stride.x, 0, stride.y])
        position.x += rest.x
        position.z += rest.z
        if lower.act != .dismount { position.y = 0 }
    }

    /// func_800D99E4
    mutating func animate(_ delta: Int) {
        let rate = lower.plays(.walk) ? walkRate(lower) : nil
        lower.playback.advance(delta: isFrozen ? 0 : delta, tracks: assets.tracks, rate: rate)
        upper.playback.advance(delta: delta, tracks: assets.tracks, rate: upper.plays(.walk) ? walkRate(upper) : nil)
    }

    /// func_800D8898
    private func walkRate(_ half: MonsterCybilHalf) -> Int {
        (detour == .strolls ? assets.walkRates : assets.chaseRates)[half.key]
    }

    // MARK: - Geometry

    /// Math_Vector2MagCalcSafeQ8
    static func length(_ way: SIMD3<Int>) -> Int {
        let x = way.x >> 4, z = way.z >> 4
        return CombatRoot.whole(x * x + z * z) << 4
    }

    /// Math_ShortestAngleGet. Unlike the usual one it counts on angles that are already within a turn.
    static func shortest(from start: Int, to end: Int) -> Int {
        let turn = end - start
        return turn >= 2048 ? turn - 4096 : turn <= -2048 ? turn + 4096 : turn
    }

    static func angle(_ point: SIMD3<Int>, from center: SIMD2<Int>) -> Int {
        CombatAngles.angle((point.x - center.x) >> 4, (point.z - center.y) >> 4)
    }

    func bearing(to point: SIMD3<Int>) -> Int { Self.angle(point, from: [position.x, position.z]) & 4095 }

    /// func_800DB6FC
    func isOnScreen(_ point: SIMD3<Int>, _ view: MonsterCybilView) -> Bool {
        view.isOnScreen(point &- Self.figure.low, point &+ Self.figure.high)
    }
}
