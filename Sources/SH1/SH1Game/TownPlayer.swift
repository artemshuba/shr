import SHCore
import SH1Assets
import simd
import Foundation

/// Unarmed digital controls for the THR sectors. Yaw zero faces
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
    package var previous: PoseSample? { locomotion == nil ? transition.previous : nil }
    package var blend: Float { transition.weight }
    private var scripted: PoseSample?
    private var cursor = PlaybackCursor(frame: HeroStance.frames.lowerBound)
    private var elapsed: Float = 0
    private var turnStart: Float = 0
    private var chordHeld = false
    private var blocked = false
    private var fallSpeedQ12 = 0
    private var lastFloorQ12: Int?
    private(set) var floorMaterial = 1
    var grounded: Bool { lastFloorQ12.map { $0 == GroanerMovement.q(-position.y) } ?? true }
    private(set) var motor: PlayerMotor?
    var locomotion: PlayerLocomotion? { motor?.legs }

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
        } else {
            start = [19.4, -51.5]
        }
        position = [start.x, collision.ground(start) ?? 0, start.y]
    }

    // Player_ControlUnfreeze(true) resets stance at the last DMS transform.
    mutating func resumeOpening(at key: OpeningTrack.Key) {
        position = key.position
        yaw = key.yaw
        cursor = PlaybackCursor(frame: HeroStance.frames.lowerBound)
        transition = PoseBlend()
        scripted = nil
    }

    mutating func stageOpening(_ key: OpeningTrack.Key, sample: PoseSample, from: PoseSample?, blend: Float) {
        position = key.position
        yaw = key.yaw
        scripted = sample
        transition = PoseBlend(from: from, weight: blend)
    }

    package var sample: PoseSample {
        scripted ?? locomotion?.sample
            ?? cursor.sample(
                range: action.animation.frames, smooth: true, loopBlend: action != .aboutFace && action != .wallStop)
    }

    private mutating func change(_ next: Action) {
        guard action != next else { return }
        gaitLink = (action == .walk && next == .run) || (action == .run && next == .walk)
        transition = PoseBlend(from: sample, weight: 0)
        elapsed = 0
        action = next
        cursor = PlaybackCursor(frame: next.animation.frames.lowerBound)
    }

    /// Sample the last completed interval without advancing the simulation.
    /// Advance from the old cursor so the last frame wraps into the first.
    func interpolated(from old: Self, fraction t: Float, step: Double) -> Self {
        var result = old
        if action != old.action { result.change(action) }
        result.cursor.advance(
            seconds: Double(t) * step, rate: action.animation.fps,
            range: action.animation.frames)
        result.transition.advance(by: (blend - result.blend) * t)
        if let locomotion {
            result.scripted = locomotion.presented(from: old.locomotion ?? PlayerLocomotion(), fraction: t)
            result.motor = motor
        }
        result.position += (position - old.position) * t
        result.yaw += (yaw - old.yaw) * t
        result.headYaw += (headYaw - old.headYaw) * t
        result.speed += (speed - old.speed) * t
        return result
    }

    mutating func releaseWeapon() {
        motor?.releaseWeapon()
    }

    mutating func updateCombat(
        _ time: CombatStep, controls: Set<Control>, running: Bool, stance: PlayerMotor.Stance,
        health: Int, contacts: Int, actors: [ActorCylinder], collision: TownCollision
    ) {
        guard time.delta > 0 else { return }
        headYaw = 0
        var motion = motor ?? PlayerMotor()
        let start = GroanerMovement.units(yaw)
        motion.update(
            time, controls: controls, running: running, stance: stance, position: position,
            facing: start, grounded: grounded, health: health, contacts: contacts, collision: collision)
        action = motion.action
        // Keep yaw continuous for presentation across the 4095 -> 0 seam.
        let angle = start + GroanerMovement.signed(motion.yaw - start)
        yaw = Float(angle) * .pi / 2048
        travelOffset = Float(motion.headingOffset) * .pi / 2048
        let point = SIMD2(GroanerMovement.q(position.x), GroanerMovement.q(-position.z))
        let grade = collision.streetSurface(point).slope
        let velocity = motion.adjustedSpeed(slope: grade)
        speed = GroanerMovement.metres(velocity)
        if let lift = motion.lift { fallSpeedQ12 = lift }
        let travel = GroanerMovement.offset((velocity * time.delta) >> 12, along: motion.heading)
        let offset = moveInCombat(time, travel: travel, actors: actors, collision: collision)
        motion.record(offset)
        motor = motion
    }

    mutating func startInjury(carrySpeed: Bool, collision: TownCollision) {
        let residual = carrySpeed ? motor?.speed ?? GroanerMovement.q(speed) : 0
        let heading = travelOffset
        stage(.idle, seconds: 0, speed: GroanerMovement.metres(residual), collision: collision)
        if carrySpeed { travelOffset = heading }
    }

    mutating func moveDuringInjury(
        _ time: CombatStep, carrySpeed: Bool, actors: [ActorCylinder],
        collision: TownCollision
    ) {
        // Player_LogicUpdate 1995–2004. A head hit keeps the incoming
        // travel direction and brakes by half of the 30 Hz 0.4 m/s step.
        let drag = ((1638 * time.delta) / 136) >> 1
        let remaining = carrySpeed ? max(0, GroanerMovement.q(speed) - drag) : 0
        speed = GroanerMovement.metres(remaining)
        let travel = GroanerMovement.offset((remaining * time.delta) >> 12, along: GroanerMovement.units(travelHeading))
        moveInCombat(time, travel: travel, actors: actors, collision: collision)
    }

    @discardableResult
    mutating func moveInCombat(
        _ time: CombatStep, travel: SIMD2<Int> = .zero, body: ActorCylinder? = nil,
        actors: [ActorCylinder], collision: TownCollision
    ) -> SIMD3<Int> {
        fallSpeedQ12 += time.gravityQ12
        let offset = SIMD3(travel.x, (fallSpeedQ12 * time.delta) >> 12, travel.y)
        let result = collision.combatMove(
            body ?? .harry(position), at: position, offset: offset, actors: actors,
            playerYaw: GroanerMovement.units(yaw))
        let y = GroanerMovement.q(-position.y)
        let floor = result.material == 0 ? (lastFloorQ12 ?? y) : result.height
        lastFloorQ12 = floor
        floorMaterial = result.material
        let dy = y + result.offset.y
        if dy > floor { fallSpeedQ12 = 0 }
        position += SIMD3(Float(result.offset.x), 0, -Float(result.offset.z)) / 4096
        position.y = -GroanerMovement.metres(min(dy, floor))
        return result.offset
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

    mutating func aim(at direction: SIMD2<Float>, limit: Float = .pi / 120) {
        guard action != .aboutFace else { return }
        yaw += (direction.yaw - yaw).wrapped.clamped(-limit...limit)
    }

    mutating func update(_ dt: Float, controls: Set<Control>, running: Bool, collision: TownCollision) {
        headYaw = 0
        // Finish settling on a curb even if input stops mid-step.
        defer { settle(dt, collision: collision) }

        let input = Input(controls, running: running)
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
        transition.advance(by: dt * 10)
        let animation = action.animation
        cursor.advance(seconds: Double(dt), rate: animation.fps, range: animation.frames)
        travelOffset = 0
        if action == .aboutFace {
            yaw = turnStart + .pi * min(1, elapsed * 3)
            speed = 0
            return
        }

        let gait = gait(input)
        travelOffset = gait.heading
        yaw += input.turn * gait.steering * (.pi / 8) * dt
        if gait.speed == 0 && action != .stepLeft && action != .stepRight {
            speed = 0
            return
        }

        accelerate(to: gait.speed, dt: dt)
        travel(dt, forward: input.forward > 0, collision: collision)
    }

    private mutating func settle(_ dt: Float, collision: TownCollision) {
        let height = collision.ground([position.x, position.z]) ?? position.y
        position.y += (height - position.y) * min(1, dt * 22)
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

    private func gait(_ input: Input) -> Gait {
        let sideways = input.side * .pi / 2
        switch action {
        case .walk: return Gait(speed: 1.4, steering: 5)
        case .run: return Gait(speed: 5, steering: 4)
        case .back: return Gait(speed: 1.15, steering: -4, heading: .pi)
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

    private mutating func travel(_ dt: Float, forward: Bool, collision: TownCollision) {
        let start = groundPosition
        let direction = SIMD2(sin(travelHeading), -cos(travelHeading))
        let next = collision.move(start, direction * (speed * dt))
        let distance = simd_distance(start, next)
        position.x = next.x
        position.z = next.y

        if distance < speed * dt * 0.15 {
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

        init(_ controls: Set<Control>, running: Bool) {
            forward = controls.axis(.forward, .backward)
            side = controls.axis(.stepRight, .stepLeft)
            turn = controls.axis(.right, .left)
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

extension TownPlayer {
    var groundPosition: SIMD2<Float> { [position.x, position.z] }

    /// Scripted movement follows authored waypoints, sampling the same ground and
    /// animation loops as normal movement, without wall stops or input steering.
    mutating func stage(
        _ action: Action, seconds dt: Float, turn: Float = 0, headYaw: Float = 0,
        speed: Float = 0, move: SIMD2<Float> = .zero, collision: TownCollision
    ) {
        motor = nil
        change(action)
        transition.advance(by: dt * 10)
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
        if let ground = collision.ground(groundPosition) {
            position.y += (ground - position.y) * min(1, dt * 22)
        }
    }

    mutating func place(at end: SIMD2<Float>, facing angle: Float, collision: TownCollision, blendToIdle: Bool = false)
    {
        fallSpeedQ12 = 0
        lastFloorQ12 = nil
        floorMaterial = 1
        motor = nil
        position = [end.x, collision.ground(end) ?? 0, end.y]
        yaw = angle
        stage(.idle, seconds: 0, collision: collision)
        if !blendToIdle { transition = PoseBlend() }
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
