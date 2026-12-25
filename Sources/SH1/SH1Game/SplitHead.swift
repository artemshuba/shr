import SHCore
import SH1Assets
import simd

/// The boss of the boiler room under the school, SplitHead_Update.
///
/// It circles Harry with a closed head and butts him. Once it is hurt it roars and opens its head. From then on it tries
/// to bite, which kills him at once, and a shot into the open jaws hurts it sixteen times as much.
struct SplitHead: Sendable {
    typealias Vector = SIMD3<Int>
    typealias Point = SIMD2<Int>

    /// Everything around it that one update reads.
    struct Surroundings {
        let collision: TownCollision
        /// The other bodies and Harry.
        let obstacles: [ActorCylinder]
        /// What was left of the last shove when Harry met a wall. The body gives way by it. Q12
        let recoil: Point
        let isHarryDead: Bool
        /// Whether the street leaves a way free, from a yaw and a distance.
        let isClear: (_ yaw: Int, _ distance: Int) -> Bool
    }

    /// What one update does to Harry and asks to hear.
    struct Result {
        var cries = [SplitHeadCry]()
        /// How far the outline pushes Harry. Q12
        var shove = Point.zero
        /// How hard the body has hit him since the last poll. Nil between the polls.
        var force: Point?
        /// The jaws have closed on him.
        var kills = false
    }

    private struct Hit {
        var amount = 0, attack = 0
    }

    static let fullHealth = 25500
    /// Below this it opens its head.
    private static let openHealth = 24000
    /// AttackType_Shotgun
    private static let shotgun = 34
    /// The point of the back whose cylinder meets walls, and its radii. Q8 and Q12
    private static let spine = SplitHeadAssets.Spot(2, [0, -57, 3])
    private static let wallRadius = 6963, biteWallRadius = 5324
    /// How near the jaws reach Harry. Q12
    private static let biteDistance = 13516
    /// The bite closes between these keys, and holds him until the last one. Q12
    private static let closing = 31 * 4096, closed = 33 * 4096, biteEnd = 37 * 4096
    /// How far the body may go into Harry before it hurts. Q12
    private static let slack = 32

    let assets: SplitHeadAssets
    private(set) var control: SplitHeadControl
    private(set) var positionQ12: Vector
    /// Whole units, unlike the other enemies.
    private(set) var health = Self.fullHealth
    private(set) var target = SplitHeadTarget()
    /// SplitHeadFlag_4. The fight has reached its second half.
    private(set) var hasOpened = false
    private(set) var pose: EnemyPose
    private(set) var hull = SplitHeadHull()
    /// SplitHead_Control_8 without EventFlag_130: it stands until the scene before the fight is over.
    var isWaiting = false
    private var hit = Hit()
    /// How far the outline has gone into Harry since the last poll.
    private var pressed = Point.zero
    private var drool = SplitHeadDrool()
    private var voice = SplitHeadVoice()

    var position: SIMD3<Float> { CombatSpace.world(positionQ12) }

    init(at p: Vector, yaw: Int, player: Vector, assets: SplitHeadAssets) {
        self.assets = assets
        positionQ12 = p
        control = SplitHeadControl(yaw: yaw, tracks: assets.tracks)
        pose = Self.pose(control, at: p, assets: assets)
        target.update(pose, at: p, player: player)
        hull.fit(pose, spots: assets.hull, isOpen: false)
    }

    private static func pose(_ control: SplitHeadControl, at p: Vector, assets: SplitHeadAssets) -> EnemyPose {
        let jaws = SplitHeadAssets.jaws.map { EnemyPose.Turn(joint: $0, yaw: control.bend >> 3, axes: .joint) }
        return EnemyPose(
            model: assets.model, sample: control.playback.sample, position: p, yaw: control.yaw,
            turns: control.bend == 0 ? [] : [.init(joint: 1, yaw: control.bend, axes: .joint)] + jaws)
    }

    mutating func hit(_ amountQ12: Int, attack: Int) {
        hit.amount += amountQ12
        hit.attack = attack
    }

    mutating func advance(_ view: SplitHeadView, in scene: Surroundings, random: inout CombatRandom) -> Result {
        var result = Result()
        takeHit(view.difficulty, isHarryDead: scene.isHarryDead)
        control.act(view, at: positionQ12, isClear: scene.isClear, random: &random)
        result.cries = control.cries
        move(view.step, in: scene)

        // The body has moved, so Harry first gets out of where it was.
        let harry = Point(view.player.x, view.player.z)
        let old = push(harry).offset
        control.animate(delta: view.step.delta, difficulty: view.difficulty, tracks: assets.tracks)
        pose = Self.pose(control, at: positionQ12, assets: assets)
        target.update(pose, at: positionQ12, player: view.player)

        hull.fit(pose, spots: assets.hull, isOpen: target.isInJaws)
        let new = push(harry &+ old)
        if !new.isMouth { pressed &+= new.offset }
        result.shove = old &+ new.offset
        if view.poll {
            result.force = Point(Self.force(pressed.x), Self.force(pressed.y))
            pressed = .zero
        }
        if closesOn(harry, distance: EnemyBearing(view.player &- positionQ12, yaw: 0).distance) {
            control.hasHarry = true
            result.kills = true
        }
        return result
    }

    // MARK: - Damage

    /// SplitHead_DamageTake. It cannot die once Harry has.
    private mutating func takeHit(_ difficulty: CombatDifficulty, isHarryDead: Bool) {
        defer { hit = Hit() }
        guard hit.amount > 0, health > 0 else { return }

        var amount = max(1, (hit.amount >> 12) >> (difficulty == .hard ? 1 : 0))
        if target.isInJaws { amount <<= difficulty != .hard && hit.attack == Self.shotgun ? 5 : 4 }
        health = max(isHarryDead ? 1 : 0, health - amount)

        if health < Self.openHealth && !hasOpened {
            control.state = .roar
            hasOpened = true
        } else if health == 0 {
            control.beginDeath()
        } else if target.isInJaws {
            control.isShaken = true
            control.wantsGrunt = true
        }
    }

    // MARK: - Movement and contact

    /// SplitHead_MovementUpdate. A cylinder around the spine keeps to the walls of the arena.
    private mutating func move(_ step: CombatStep, in scene: Surroundings) {
        let motion = control.playback.motion
        let spine = CombatSpace.world(pose.joint(Self.spine))
        let radius = motion == .bite || motion == .swallow ? Self.biteWallRadius : Self.wallRadius
        let body = ActorCylinder(
            point: [spine.x, spine.z], bottom: position.y, top: spine.y, radius: GroanerMovement.metres(radius),
            priority: .high)
        let stride = EnemyStride.offset(speed: control.speed, delta: step.delta, along: control.yaw)
        let way = stride &+ scene.recoil
        let move = scene.collision.combatMove(
            body, at: position, offset: [way.x, 0, way.y], actors: scene.obstacles)
        positionQ12 &+= move.offset
        positionQ12.y = min(positionQ12.y, move.height)
    }

    /// Harry in the jaws goes nowhere.
    private mutating func push(_ harry: Point) -> (offset: Point, isMouth: Bool) {
        control.hasHarry ? (.zero, false) : hull.push(harry, key: control.playback.frame)
    }

    /// The square of how far the body has gone into Harry on one axis.
    private static func force(_ depth: Int) -> Int {
        let excess = max(0, abs(depth) - slack) >> 4
        return depth <= 0 ? -excess * excess : excess * excess
    }

    /// Harry stands between the jaws and touches both of them while they close.
    private func closesOn(_ harry: Point, distance: Int) -> Bool {
        guard target.isInJaws, !control.hasHarry, distance < Self.biteDistance else { return false }

        let radius: Int
        switch control.playback.time {
        case Self.closing..<Self.closed:
            radius = ((SplitHeadHull.harryRadius * (control.playback.time - Self.closing)) >> 12) >> 1
        case Self.closed..<Self.biteEnd: radius = SplitHeadHull.harryRadius
        default: return false
        }
        let points = hull.points
        return SplitHeadEdge(harry, from: points[0], to: points[1]).distance < radius
            && SplitHeadEdge(harry, from: points[0], to: points[8]).distance < radius
    }

    // MARK: - Drool and voice

    mutating func drip(_ step: CombatStep, random: inout CombatRandom) -> SplitHeadDrool.Drop? {
        guard step.control > 0 else { return nil }

        return drool.drip(control, pose: pose, spots: assets.droolSpots, random: &random)
    }

    /// The threads in the open jaws, or none.
    mutating func strands(_ step: CombatStep) -> [DroolStrand] {
        guard drool.hangs(control.playback, control: step.control) else { return [] }

        return assets.strands.map { strand in
            DroolStrand(
                from: pose.joint(assets.droolSpots[strand.from]), to: pose.joint(assets.droolSpots[strand.to]),
                picture: strand.picture, glow: drool.glow)
        }
    }

    /// The steps and the voice that this update starts.
    mutating func sing(
        _ step: CombatStep, random: inout CombatRandom
    ) -> (steps: [SplitHeadVoice.Step], voice: CombatCue?) {
        let steps = voice.step(
            key: control.playback.frame, strideRate: control.strideRate, yaw: control.yaw, random: &random)
        let cue = voice.speak(
            call: control.wantsCall, grunt: control.wantsGrunt, delta: step.delta, random: &random)
        control.wantsCall = false
        control.wantsGrunt = false
        return (steps, cue)
    }
}
