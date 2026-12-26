import SHCore
import SH1Assets
import simd
import Foundation

/// Unarmed controls for the THR sectors. Yaw zero faces
/// increasing PS1 Z, which is negative Z in the renderer.
package struct TownPlayer: Sendable {
    package enum Action: String, Sendable {
        case idle, walk, run, back, stepLeft, stepRight, runLeft, runRight
        case turnLeft, turnRight, aboutFace, wallStop

        package var animation: (frames: ClosedRange<Int>, fps: Double) {
            switch self {
            case .idle: (HeroStance.frames, 10)
            case .walk: (1...23, 22)
            case .run: (26...45, 30)
            case .back: (46...69, 23)
            case .stepLeft: (70...94, 30)
            case .stepRight: (95...119, 30)
            case .runLeft: (121...133, 20)
            case .runRight: (136...148, 20)
            case .turnLeft: (180...192, 15)
            case .turnRight: (193...205, 15)
            case .aboutFace: (206...217, 28)
            case .wallStop: (150...159, 15)
            }
        }
    }

    /// Radians per second for ``steer(toward:seconds:rate:)``.
    static let steeringRate: Float = 2 * .pi
    static let quickSteeringRate: Float = 3 * .pi
    /// Weight per second of the link between a walk and a run, HARRY_BASE_ANIM_INFOS[0].
    private static let gaitLinkRate: Float = 10

    package private(set) var position: SIMD3<Float>
    package private(set) var yaw: Float = 0
    package private(set) var headYaw: Float = 0
    private var travelOffset: Float = 0
    var travelHeading: Float { yaw + travelOffset }
    package private(set) var action = Action.idle
    package private(set) var speed: Float = 0
    private var transition = PoseBlend()
    private var gaitLink = false
    var changingGait: Bool { motor?.legs.changingGait ?? (gaitLink && transition.weight < 1) }
    package var previous: PoseSample? {
        leftReaction != nil ? reactionEnd?.pose : locomotion == nil ? transition.previous : nil
    }
    package var blend: Float {
        leftReaction != nil ? Float(locomotion?.alpha ?? 0) / 4096 : transition.weight
    }
    /// The last pose of a blow, a hold or a fall.
    private var reactionEnd: (pose: PoseSample, bank: HarryReaction)?
    /// The bank of that pose, as long as he still goes from it to the one that he stands in.
    package var leftReaction: HarryReaction? {
        guard let reactionEnd, let locomotion, locomotion.linking, locomotion.weaponTrack == nil else { return nil }

        return reactionEnd.bank
    }
    /// How tired he was when the reaction began.
    private var endurance = PlayerExhaustion()
    /// Weight per second of ``transition``.
    private var linkRate: Float { gaitLink ? Self.gaitLinkRate : Float(action.motion.track.blend) }
    private var scripted: PoseSample?
    /// Whether a scene decides how he looks.
    package var isStaged: Bool { scripted != nil && motor == nil }
    private var blendsFromScene = false
    /// Whether he still blends from a pose of a scene. Its keys are in the bank of the map.
    package var leavesScene: Bool { blendsFromScene && motor == nil && transition.weight < 1 }
    private var heldTorso: PoseSample?
    /// What his arms did with the weapon when an event took his controls. It fades as ``blend`` grows.
    package var fadingTorso: PoseSample? { motor == nil && transition.weight < 1 ? heldTorso : nil }
    /// Whether the right arm holds up the lighter over every animation.
    package private(set) var carriesLighter = false
    /// The raised right hand from Harry's feet, with the arm in the pose of the lighter and Harry facing -Z.
    private static let raisedHand = SIMD3<Float>(0.03, 1.3, -0.35)
    /// Where the lighter burns, while he carries it.
    var lighterHand: SIMD3<Float>? {
        guard carriesLighter else { return nil }

        return position + simd_quatf(angle: -yaw, axis: [0, 1, 0]).act(Self.raisedHand)
    }
    private var cursor = PlaybackCursor(frame: HeroStance.frames.lowerBound)
    /// Keys per second of the current stride when the stick sets it.
    private var strideRate: Double?
    private var elapsed: Float = 0
    private var turnStart: Float = 0
    private var chordHeld = false
    private var blocked = false
    private var fallSpeedQ12 = 0
    /// How far the body of a boss moves him with his next step, native Q12.
    var shove = SIMD2<Int>.zero
    /// How far he has gone on his own legs since the world has last read it.
    var way = WalkedWay()
    /// The part of the last ``shove`` that a wall has taken, turned back.
    private(set) var recoil = SIMD2<Int>.zero
    private var lastFloorQ12: Int?
    /// The floor that a room has everywhere, whatever is in its map, native Q12.
    var levelFloorQ12: Int?
    /// Where a scene has him climb a ladder, away from any floor.
    private var climbingHeight: Float?
    /// How his last step takes him over an edge.
    private(set) var edge: PlayerFall?
    private(set) var floorMaterial = 1
    var grounded: Bool { lastFloorQ12.map { $0 == GroanerMovement.q(-position.y) } ?? true }
    /// How far the hop of a run, a jump or a fall has him over the floor, in metres.
    package var heightOverFloor: Float {
        guard let lastFloorQ12 else { return 0 }

        return max(0, position.y + GroanerMovement.metres(lastFloorQ12))
    }
    private(set) var motor: PlayerMotor?
    /// What the options change about his walk.
    var habits = WalkingHabits()
    var locomotion: PlayerLocomotion? { motor?.legs }
    /// The row of HARRY_BASE_ANIM_INFOS that his legs play. Nil in a pose of a scene and under those of a weapon.
    var baseMotion: PlayerLocomotion.Motion? {
        guard let locomotion else { return isStaged ? nil : action.motion }

        return locomotion.weaponTrack == nil && !locomotion.changingGait ? locomotion.motion : nil
    }

    init(collision: TownCollision, opening: OpeningTrack? = nil) {
        if let last = opening?.keys.last {
            position = last.position
            yaw = last.yaw
            return
        }
        let start: SIMD2<Float>
        if collision.location == .cafe {
            // PAL ANIM/CAFE.DMS, HERO at frame 308, when control returns
            // after Cybil leaves. Position in Q8, one turn is 4096 units.
            start = [489 / 256, -69136 / 256]
            yaw = -1934 * Float.pi / 2048
        } else if collision.location == .boilerRoom {
            // MAP_POINTS[0] of MAP1_S05, before the pit.
            start = [19.72, 23.1]
        } else if collision.location == .mall {
            // Where the scene of MAP4_S03 before the fight leaves him.
            start = [120, -141.5]
            yaw = -.pi / 4
        } else if collision.location == .roof {
            // Where the scene of MAP4_S05 before the fight leaves him, under the moth.
            start = [-120, -109]
            yaw = .pi / 2
        } else if collision.location == .carousel {
            // func_800E2724 of MAP6_S04, where the fight begins.
            start = [25, -100]
            yaw = -.pi / 8
        } else if collision.location == .nowhere {
            // LAST5.DMS, HERO at frame 68, before the Incubator.
            start = [139.7, 105.1]
        } else {
            start = [19.4, -51.5]
        }
        position = [start.x, collision.ground(start) ?? 0, start.y]
    }

    // Player_ControlUnfreeze(true) resets stance at the last DMS transform.
    mutating func resumeOpening(at key: OpeningTrack.Key) {
        leaveFloor()
        position = key.position
        yaw = key.yaw
        cursor = PlaybackCursor(frame: HeroStance.frames.lowerBound)
        transition = PoseBlend()
        scripted = nil
    }

    mutating func stageOpening(_ key: OpeningTrack.Key, sample: PoseSample, from: PoseSample?, blend: Float) {
        stage(at: key.position, facing: key.yaw, sample: sample, blend: PoseBlend(from: from, weight: blend))
    }

    /// A scene decides where Harry is and how he looks.
    mutating func stage(at point: SIMD3<Float>, facing angle: Float, sample: PoseSample, blend: PoseBlend) {
        leaveFloor()
        position = point
        yaw = angle
        motor = nil
        action = .idle
        speed = 0
        headYaw = 0
        scripted = sample
        transition = blend
    }

    /// A cutscene poses Harry where he stands.
    mutating func hold(_ sample: PoseSample, blend: PoseBlend) {
        speed = 0
        scripted = sample
        transition = blend
    }

    /// Player_ControlUnfreeze(true) after the lighter scene. The pose changes at once.
    mutating func carryLighter() {
        carriesLighter = true
        action = .idle
        elapsed = 0
        cursor = PlaybackCursor(frame: HeroStance.frames.lowerBound)
        transition = PoseBlend()
        scripted = nil
    }

    package var sample: PoseSample {
        scripted ?? locomotion?.sample
            ?? cursor.sample(
                range: action.animation.frames, smooth: true, loopBlend: action != .aboutFace && action != .wallStop)
    }

    /// The pose of a scene and the legs of an encounter give way even to the same action.
    private mutating func change(_ next: Action) {
        guard action != next || scripted != nil || motor != nil else { return }

        gaitLink = (action == .walk && next == .run) || (action == .run && next == .walk)
        transition = PoseBlend(from: sample, weight: 0)
        blendsFromScene = isStaged
        heldTorso = nil
        scripted = nil
        motor = nil
        elapsed = 0
        strideRate = nil
        action = next
        cursor = PlaybackCursor(frame: next.animation.frames.lowerBound)
    }

    /// Sample the last completed interval without advancing the simulation.
    /// Advance from the old cursor so the last frame wraps into the first.
    func interpolated(from old: Self, fraction t: Float, step: Double) -> Self {
        var result = old
        if action != old.action { result.change(action) }
        result.cursor.advance(
            seconds: Double(t) * step, rate: strideRate ?? action.animation.fps,
            range: action.animation.frames)
        result.transition.advance(by: (blend - result.blend) * t)
        if let locomotion {
            result.scripted = locomotion.presented(from: old.locomotion ?? locomotion, fraction: t)
            result.motor = motor
            result.reactionEnd = reactionEnd
        }
        result.position += (position - old.position) * t
        if let floor = lastFloorQ12, let oldFloor = old.lastFloorQ12 {
            result.lastFloorQ12 = oldFloor + Int(Float(floor - oldFloor) * t)
        }
        result.yaw += (yaw - old.yaw) * t
        result.headYaw += (headYaw - old.headYaw) * t
        result.speed += (speed - old.speed) * t
        return result
    }

    mutating func releaseWeapon() {
        motor?.releaseWeapon()
    }

    /// Inventory_ExitAnimEquippedItemUpdate: Harry stands still at once, unless he turns around or jumps back.
    mutating func standStill() {
        guard motor?.isCommitted != true, action != .aboutFace else { return }

        speed = 0
        headYaw = 0
        if motor != nil {
            motor?.standStill()
            action = .idle
            return
        }

        action = .idle
        elapsed = 0
        strideRate = nil
        cursor = PlaybackCursor(frame: HeroStance.frames.lowerBound)
        transition = PoseBlend()
        scripted = nil
    }

    /// One whole update of Player_LogicUpdate and Player_PositionUpdate, without a weapon that turns Harry between.
    mutating func updateCombat(
        _ time: CombatStep, controls: Set<Control>, stick: PlayerStick = .neutral, running: Bool,
        stance: PlayerMotor.Stance, health: Int, contacts: Int, actors: [ActorCylinder], collision: TownCollision
    ) {
        stepInCombat(
            time, controls: controls, stick: stick, running: running, stance: stance, health: health,
            contacts: contacts, collision: collision)
        travelInCombat(time, actors: actors, collision: collision)
    }

    /// Player_LowerBodyUpdate. It chooses the speed and turns Harry, who stays where he is.
    mutating func stepInCombat(
        _ time: CombatStep, controls: Set<Control>, stick: PlayerStick = .neutral, running: Bool,
        stance: PlayerMotor.Stance, health: Int, contacts: Int, collision: TownCollision
    ) {
        guard time.delta > 0 else { return }

        headYaw = 0
        var motion = motor ?? PlayerMotor(standing: standingLegs)
        let start = GroanerMovement.units(yaw)
        motion.update(
            time, controls: controls, stick: stick, running: running, stance: stance, habits: habits,
            position: position,
            facing: start, grounded: grounded, health: health, contacts: contacts, collision: collision)
        action = motion.action
        // Keep yaw continuous for presentation across the 4095 -> 0 seam.
        let angle = start + GroanerMovement.signed(motion.yaw - start)
        yaw = Float(angle) * .pi / 2048
        travelOffset = Float(motion.headingOffset) * .pi / 2048
        if !motion.legs.linking { reactionEnd = nil }
        if let lift = motion.lift { fallSpeedQ12 = lift }
        motor = motion
    }

    /// Player_PositionUpdate. Harry moves along the heading that the torso left him with.
    mutating func travelInCombat(_ time: CombatStep, actors: [ActorCylinder], collision: TownCollision) {
        guard time.delta > 0, var motion = motor else { return }

        motion.face(GroanerMovement.units(yaw))
        let point = SIMD2(GroanerMovement.q(position.x), GroanerMovement.q(-position.z))
        let velocity = motion.adjustedSpeed(slope: collision.streetSurface(point).slope)
        speed = GroanerMovement.metres(velocity)
        let travel = GroanerMovement.offset((velocity * time.delta) >> 12, along: motion.heading)
        let offset = moveInCombat(time, travel: travel, actors: actors, collision: collision)
        motion.record(offset)
        way.add(Double(simd_length(SIMD2(Float(offset.x), Float(offset.z)))) / 4096, as: action)
        motor = motion
    }

    mutating func startInjury(momentum: InjuryMomentum, collision: TownCollision) {
        let residual = GroanerMovement.metres(motor?.speed ?? GroanerMovement.q(speed)), heading = travelOffset
        motor.map { endurance = $0.legs.exhaustion }
        reactionEnd = nil
        stage(.idle, seconds: 0, speed: momentum.speed(from: residual), collision: collision)
        // The encounter shows the blend into the reaction itself.
        transition = PoseBlend()
        travelOffset = momentum.heading(from: heading)
    }

    /// Player_ExtraStateSet with PlayerState_None. He stands up straight before he can go on.
    mutating func recover(from pose: PoseSample, in bank: HarryReaction) {
        motor = PlayerMotor(standing: PlayerLocomotion(exhaustion: endurance))
        reactionEnd = (pose, bank)
        action = .idle
        speed = 0
        travelOffset = 0
    }

    mutating func moveDuringInjury(
        _ time: CombatStep, momentum: InjuryMomentum, jolt: SIMD2<Int> = .zero, body: ActorCylinder? = nil,
        actors: [ActorCylinder], collision: TownCollision
    ) {
        let remaining = momentum == .none ? 0 : max(0, GroanerMovement.q(speed) - momentum.drag(time.delta))
        speed = GroanerMovement.metres(remaining)
        let travel = GroanerMovement.offset((remaining * time.delta) >> 12, along: GroanerMovement.units(travelHeading))
        moveInCombat(time, travel: travel &+ jolt, body: body, actors: actors, collision: collision)
    }

    @discardableResult
    mutating func moveInCombat(
        _ time: CombatStep, travel: SIMD2<Int> = .zero, body: ActorCylinder? = nil,
        actors: [ActorCylinder], collision: TownCollision
    ) -> SIMD3<Int> {
        let way = travel &+ shove
        let offset = SIMD3(way.x, fall(time), way.y)
        let result = collision.combatMove(
            body ?? .harry(position), at: position, offset: offset, actors: actors,
            playerYaw: GroanerMovement.units(yaw))
        recoil = Self.recoil(from: shove, way: way, taken: [result.offset.x, result.offset.z])
        shove = .zero
        let y = GroanerMovement.q(-position.y)
        let floor = result.material == 0 ? (lastFloorQ12 ?? y) : (levelFloorQ12 ?? result.height)
        floorMaterial = result.material
        position += SIMD3(Float(result.offset.x), 0, -Float(result.offset.z)) / 4096
        let height = land(at: y + result.offset.y, floor: floor)
        edge = nil
        if floor - height >= PlayerFall.drop {
            // Player_PositionUpdate looks where he has really gone. Somebody who stands goes along the axis.
            let way = CombatAngles.angle(result.offset.x, result.offset.z)
            edge = PlayerFall(way: way, facing: GroanerMovement.units(yaw))
        }

        return result.offset
    }

    /// Gravity turns the jump of a run around.
    ///
    /// - Returns: How far he goes down with this step, native Q12.
    private mutating func fall(_ time: CombatStep) -> Int {
        fallSpeedQ12 += time.gravityQ12
        return (fallSpeedQ12 * time.delta) >> 12
    }

    /// The end of Player_PositionUpdate. He falls to a lower floor, but a higher one lifts him at once.
    ///
    /// - Parameters:
    ///   - height: Where his fall takes him, native Q12. Positive is down.
    ///   - floor: The floor under his new place in the same units.
    /// - Returns: Where he is now.
    @discardableResult
    private mutating func land(at height: Int, floor: Int) -> Int {
        lastFloorQ12 = floor
        if height > floor { fallSpeedQ12 = 0 }
        let height = min(height, floor)
        position.y = -GroanerMovement.metres(height)
        return height
    }

    /// Something else than his legs decides about his height. He stands wherever it puts him.
    private mutating func leaveFloor() {
        fallSpeedQ12 = 0
        lastFloorQ12 = nil
    }

    /// Player_PositionUpdate in MAP1_S05. What Harry cannot give way by, the boss has to.
    private static func recoil(from shove: SIMD2<Int>, way: SIMD2<Int>, taken: SIMD2<Int>) -> SIMD2<Int> {
        func rest(_ shove: Int, _ way: Int, _ taken: Int) -> Int {
            guard shove != 0, (way < 0) != (taken < 0) || abs(way) >= abs(taken) else { return 0 }

            return taken - way
        }
        return [rest(shove.x, way.x, taken.x), rest(shove.y, way.y, taken.y)]
    }

    /// The hold decides where Harry is and how he turns. Gravity and walls still apply.
    mutating func movePinned(
        _ time: CombatStep, to placement: PlayerPin.Placement, body: PlayerPin.Body,
        actors: [ActorCylinder], collision: TownCollision
    ) {
        faceInCombat(placement.yaw)
        position.x = GroanerMovement.metres(placement.point.x)
        position.z = -GroanerMovement.metres(placement.point.y)
        moveInCombat(time, body: .harry(position, pinned: body), actors: actors, collision: collision)
    }

    mutating func resumeCombat(from key: Int) {
        var motion = motor ?? PlayerMotor()
        motion.resume(from: key)
        motor = motion
        action = .idle
        speed = 0
        travelOffset = 0
    }

    mutating func faceInCombat(_ heading: Int) {
        guard action != .aboutFace else { return }
        let start = GroanerMovement.units(yaw)
        yaw = Float(start + GroanerMovement.signed(heading - start)) * .pi / 2048
    }

    /// Camera-relative movement turns Harry faster than the original steering does.
    mutating func steer(toward heading: MoveHeading, seconds dt: Float, rate: Float = steeringRate) {
        switch action {
        case .idle, .walk, .run, .turnLeft, .turnRight: break
        case .back: guard heading.backsUp else { return }
        case .stepLeft, .stepRight, .runLeft, .runRight, .aboutFace, .wallStop: return
        }

        let limit = rate * dt
        let turn = (heading.facing - yaw).wrapped.clamped(-limit...limit)
        yaw += turn
        // Turning away from a wall lets him walk again.
        if abs(turn) > limit / 2 { blocked = false }
    }

    mutating func aim(at direction: SIMD2<Float>, limit: Float = .pi / 120) {
        guard action != .aboutFace else { return }
        yaw += (direction.yaw - yaw).wrapped.clamped(-limit...limit)
    }

    /// The story's own controls, which the player holds.
    mutating func update(
        _ dt: Float, controls: Set<Control>, stick: PlayerStick = .neutral, running: Bool, collision: TownCollision
    ) {
        hop()
        move(dt, controls: controls, stick: stick, running: running, collision: collision)
    }

    /// Player_ControlFreeze: a scene has his controls. He stops and lands, but func_B8 of the map has no hop.
    mutating func rest(_ dt: Float, collision: TownCollision) {
        move(dt, controls: [], stick: .neutral, running: false, collision: collision)
    }

    /// Player_LowerBodyUpdate reads the state and the key that the update before has left.
    private mutating func hop() {
        guard motor == nil, scripted == nil, grounded,
            let lift = action.motion.hop(at: cursor.frame)
        else { return }

        fallSpeedQ12 = lift
    }

    private mutating func move(
        _ dt: Float, controls: Set<Control>, stick: PlayerStick, running: Bool, collision: TownCollision
    ) {
        headYaw = 0
        // He comes down to the floor of his new place even if the input stops in the air.
        defer { settle(dt, collision: collision) }

        let input = Input(controls, stick: stick, running: running)
        if input.chord && !chordHeld && action != .aboutFace {
            blocked = false
            turnStart = yaw
            change(.aboutFace)
        }
        chordHeld = input.chord
        if input.forward <= 0 || input.turn != 0 { blocked = false }

        if canChangeAction(after: dt) {
            if action == .aboutFace { yaw = turnStart + .pi }
            change(nextAction(input))
        }

        elapsed += dt
        transition.advance(by: dt * linkRate)
        let animation = action.animation
        strideRate = strideRate(stick)
        cursor.advance(seconds: Double(dt), rate: strideRate ?? animation.fps, range: animation.frames)
        travelOffset = 0
        if action == .aboutFace {
            yaw = turnStart + .pi * min(1, elapsed * 3)
            speed = 0
            return
        }

        let gait = gait(input, stick: stick, zone: collision.runZones.pace(at: groundPosition))
        travelOffset = gait.heading
        yaw += input.turn * gait.steering * (.pi / 8) * dt
        if gait.speed == 0 && action != .stepLeft && action != .stepRight {
            speed = 0
            return
        }

        accelerate(to: gait.speed, dt: dt)
        travel(dt, forward: input.forward > 0, collision: collision)
    }

    /// A scene keeps him at a height of its own, or lets him go to the floor.
    mutating func lift(to height: Float?, collision: TownCollision) {
        defer { climbingHeight = height }
        guard height != nil || climbingHeight != nil else { return }

        leaveFloor()
        position.y = height ?? collision.ground(groundPosition) ?? position.y
    }

    /// The height of Player_PositionUpdate over the floor of the story. Without a floor the last one counts.
    private mutating func settle(_ dt: Float, collision: TownCollision) {
        guard climbingHeight == nil, dt > 0 else { return }

        let y = GroanerMovement.q(-position.y)
        let ground = collision.ground(groundPosition).map { levelFloorQ12 ?? GroanerMovement.q(-$0) }
        land(at: y + fall(CombatStep(seconds: dt)), floor: ground ?? lastFloorQ12 ?? y)
    }

    /// Only the about-face and the wall stop play to the end.
    private func canChangeAction(after dt: Float) -> Bool {
        let clip = action.animation
        let oneShot = action == .aboutFace || action == .wallStop
        return !oneShot || elapsed + dt >= Float(clip.frames.count) / Float(clip.fps)
    }

    private func nextAction(_ input: Input) -> Action {
        if input.forward > 0 { return blocked ? .idle : input.running ? .run : .walk }
        if input.forward < 0 { return .back }
        if input.side < 0 { return input.running ? .runLeft : .stepLeft }
        if input.side > 0 { return input.running ? .runRight : .stepRight }
        if input.turn != 0 { return input.turn > 0 ? .turnRight : .turnLeft }
        return .idle
    }

    /// Movement here stops with the input, so no tilt outlives the stick.
    private func pace(_ stick: PlayerStick) -> StickPace {
        var pace = StickPace(stick: stick)
        pace.latch(forward: action != .back)
        return pace
    }

    private func strideRate(_ stick: PlayerStick) -> Double? {
        let motion: PlayerLocomotion.Motion
        switch action {
        case .walk: motion = .walk
        case .run: motion = .run
        case .back: motion = .back
        default: return nil
        }

        return pace(stick).keyRate(motion, key: cursor.frame).map { Double($0) / 4096 }
    }

    private func gait(_ input: Input, stick: PlayerStick, zone: RunZones.Pace) -> Gait {
        let sideways = input.side * .pi / 2
        let pace = pace(stick)
        // Dividing Q12 by 4096 would turn the authored 1.4 into 1.3999.
        func speed(_ digital: Float, _ limit: Int, of range: StickPace.Range) -> Float {
            limit == range.fastest ? digital : GroanerMovement.metres(limit)
        }

        switch action {
        case .walk: return Gait(speed: speed(1.4, pace.speed(in: .walk), of: .walk), steering: 5)
        case .run:
            let limit = pace.runSpeed(zone, key: cursor.frame)
            return Gait(speed: GroanerMovement.metres(limit), steering: 4)
        case .back:
            return Gait(
                speed: speed(1.15, pace.speed(in: .back), of: .back), steering: habits.reversesRetreat ? 4 : -4,
                heading: .pi)
        case .stepLeft, .stepRight:
            let phase = cursor.frame - action.animation.frames.lowerBound
            return Gait(speed: (5...16).contains(phase) ? 1.25 : 0, steering: 3, heading: sideways)
        case .runLeft, .runRight: return Gait(speed: 3.1739, steering: 4, heading: sideways)
        case .wallStop: return Gait(speed: 0, steering: 2)
        default: return Gait(speed: 0, steering: input.running ? 10 : 7)
        }
    }

    private mutating func accelerate(to target: Float, dt: Float) {
        let acceleration: Float = action == .run && speed >= 3.5 ? 0.25 : (target > 3 ? 22.5 : 12)
        speed = speed < target ? min(target, speed + acceleration * dt) : max(target, speed - 24 * dt)
    }

    /// Player_PositionUpdate takes some speed away on stairs and ramps, up and down alike.
    private func slowed(by slope: SIMD2<Int>) -> Float {
        guard slope != .zero else { return speed }

        let heading = GroanerMovement.units(travelHeading)
        return GroanerMovement.metres(PlayerMotor.adjusted(GroanerMovement.q(speed), along: heading, slope: slope))
    }

    private mutating func travel(_ dt: Float, forward: Bool, collision: TownCollision) {
        let start = groundPosition
        let direction = SIMD2(sin(travelHeading), -cos(travelHeading))
        let velocity = slowed(by: collision.slope(at: start))
        let next = collision.move(start, direction * (velocity * dt))
        let distance = simd_distance(start, next)
        position.x = next.x
        position.z = next.y
        way.add(Double(distance), as: action)

        if distance < velocity * dt * 0.15 {
            if action == .run && speed > 2 && !blocked { change(.wallStop) }
            blocked = forward
            speed = 0
        } else if distance > 0.001 {
            blocked = false
        }
    }
}

extension TownPlayer {
    private struct Input {
        let forward, side, turn: Float
        let chord, running: Bool

        init(_ controls: Set<Control>, stick: PlayerStick, running: Bool) {
            forward = controls.axis(.forward, .backward)
            side = controls.axis(.stepRight, .stepLeft)
            turn = controls.axis(.right, .left) * stick.strength.x
            chord = controls.contains(.stepLeft) && controls.contains(.stepRight)
            self.running = running
        }
    }

    /// Speed in m/s and the travel direction relative to the body. Digital
    /// steering is expressed in sixteenths of a revolution per second.
    private struct Gait {
        let speed, steering: Float
        var heading: Float = 0
    }
}

extension TownPlayer.Action {
    /// The original motion whose keys this action plays.
    fileprivate var motion: PlayerLocomotion.Motion {
        switch self {
        case .idle: .idle
        case .walk: .walk
        case .run: .run
        case .back: .back
        case .stepLeft: .stepLeft
        case .stepRight: .stepRight
        case .runLeft: .runLeft
        case .runRight: .runRight
        case .turnLeft: .turnLeft
        case .turnRight: .turnRight
        case .aboutFace: .quickRight
        case .wallStop: .wallRight
        }
    }
}

extension TownPlayer {
    var groundPosition: SIMD2<Float> { [position.x, position.z] }

    /// Where the story's stride stands, for its footsteps. A pose that still blends in
    /// counts as the link before the animation, which has no contacts.
    func footing(scripted: Bool) -> PlayerFootsteps.Frame {
        let motion = action.motion
        return PlayerFootsteps.Frame(
            motion: motion, status: transition.weight < 1 ? motion.linkStatus : motion.activeStatus,
            key: cursor.frame, scripted: scripted)
    }

    /// Scripted movement follows authored waypoints, sampling the same ground and
    /// animation loops as normal movement, without wall stops or input steering.
    mutating func stage(
        _ action: Action, seconds dt: Float, turn: Float = 0, headYaw: Float = 0,
        speed: Float = 0, move: SIMD2<Float> = .zero, collision: TownCollision
    ) {
        change(action)
        strideRate = nil
        transition.advance(by: dt * linkRate)
        cursor.advance(seconds: Double(dt), rate: action.animation.fps, range: action.animation.frames)
        blocked = false
        chordHeld = false
        yaw += turn
        self.headYaw = headYaw
        // Scripted steps use the forward heading, including during a turn.
        self.speed = speed
        travelOffset = 0
        position.x += move.x
        position.z += move.y
        settle(dt, collision: collision)
    }

    mutating func place(at end: SIMD2<Float>, facing angle: Float, collision: TownCollision, blendToIdle: Bool = false)
    {
        leaveFloor()
        floorMaterial = 1
        position = [end.x, collision.ground(end) ?? 0, end.y]
        yaw = angle
        stage(.idle, seconds: 0, collision: collision)
        if !blendToIdle { transition = PoseBlend() }
    }

    /// An event takes his controls in the middle of an encounter. He blends to idle from whatever he does.
    ///
    /// - Parameters:
    ///   - body: The pose of a kick or another action of the whole body.
    ///   - torso: The pose of his arms, where it is not the one of his legs.
    mutating func leaveEncounter(body: PoseSample?, torso: PoseSample?, collision: TownCollision) {
        place(at: groundPosition, facing: yaw, collision: collision, blendToIdle: true)
        if let body { transition = PoseBlend(from: body, weight: 0) }
        heldTorso = torso
    }

    /// The legs that an encounter takes over from the story's own controls.
    private var standingLegs: PlayerLocomotion {
        guard let previous = transition.previous, !blendsFromScene else {
            let isIdle = action == .idle
            return PlayerLocomotion(standing: true, from: isIdle ? cursor.frame : HeroStance.frames.lowerBound)
        }

        return PlayerLocomotion(from: previous.frame, alpha: Int(transition.weight * 4096))
    }
}

/// HARRY_BASE_ANIM_INFOS[4...5]. The cutscene controller checks contacts
/// before Player_AnimUpdate advances the loop. DMS owns translation only.
struct HarryWalk: Sendable {
    private var blend = 0
    private var cursor = PlaybackCursor(frame: 1)
    private var previousFrame = 1

    var sample: PoseSample {
        cursor.sample(range: TownPlayer.Action.walk.animation.frames, smooth: true, loopBlend: true)
    }

    mutating func tick(effective: Int) -> Bool {
        // Anim_BlendLinear links to active walk at key 1, dropping overshoot.
        if blend < 4096 {
            blend += 50 * effective
            return false
        }
        let frame = cursor.frame
        let contact = (previousFrame < 6 && frame >= 6) || (previousFrame < 18 && frame >= 18)
        previousFrame = frame
        let walk = TownPlayer.Action.walk.animation
        cursor.advance(seconds: Double(effective) / 4096, rate: walk.fps, range: walk.frames)
        return contact
    }
}
