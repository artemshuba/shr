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
    private var travelOffset: Float = 0
    var travelHeading: Float { yaw + travelOffset }
    package private(set) var action = Action.idle
    package private(set) var speed: Float = 0
    private var transition = PoseBlend()
    package var previous: PoseSample? { transition.previous }
    package var blend: Float { transition.weight }
    private var scripted: PoseSample?
    private var cursor = PlaybackCursor(frame: HeroStance.frames.lowerBound)
    private var elapsed: Float = 0
    private var turnStart: Float = 0
    private var chordHeld = false
    private var blocked = false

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

    mutating func stageOpening(_ key: OpeningTrack.Key, sample: PoseSample, from: PoseSample?, blend: Float) {
        position = key.position
        yaw = key.yaw
        scripted = sample
        transition = PoseBlend(from: from, weight: blend)
    }

    package var sample: PoseSample {
        scripted ?? cursor.sample(range: action.animation.frames, smooth: true, loopBlend: action != .aboutFace && action != .wallStop)
    }

    private mutating func change(_ next: Action) {
        guard action != next else { return }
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
        result.cursor.advance(seconds: Double(t) * step, rate: action.animation.fps,
                              range: action.animation.frames)
        result.transition.advance(by: (blend - result.blend) * t)
        result.position += (position - old.position) * t
        result.yaw += (yaw - old.yaw) * t
        result.speed += (speed - old.speed) * t
        return result
    }

    mutating func update(_ dt: Float, controls: Set<Control>, running: Bool, collision: TownCollision) {
        defer {
            // Finish settling on a curb even if input stops mid-step.
            let height = collision.ground([position.x, position.z]) ?? position.y
            position.y += (height - position.y) * min(1, dt * 22)
        }
        let forward = controls.axis(.forward, .backward)
        let side = controls.axis(.stepRight, .stepLeft)
        let turn = controls.axis(.right, .left)
        let chord = controls.contains(.stepLeft) && controls.contains(.stepRight)
        if chord && !chordHeld && action != .aboutFace {
            blocked = false
            turnStart = yaw
            change(.aboutFace)
        }
        chordHeld = chord
        if forward <= 0 || turn != 0 { blocked = false }
        let clip = action.animation
        let oneShot = action == .aboutFace || action == .wallStop
        if !oneShot || elapsed + dt >= Float(clip.frames.count) / Float(clip.fps) {
            if action == .aboutFace { yaw = turnStart + .pi }
            let next: Action
            if forward > 0 && blocked { next = .idle }
            else if forward > 0 { next = running ? .run : .walk }
            else if forward < 0 { next = .back }
            else if side < 0 { next = running ? .runLeft : .stepLeft }
            else if side > 0 { next = running ? .runRight : .stepRight }
            else if turn != 0 { next = turn > 0 ? .turnRight : .turnLeft }
            else { next = .idle }
            change(next)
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

        // Digital steering is expressed in sixteenths of a revolution per second.
        var steering: Float = running ? 10 : 7
        var target: Float = 0
        var heading: Float = 0
        switch action {
        case .walk: target = 1.4; steering = 5
        case .run: target = 5; steering = 4
        case .back: target = 1.15; steering = -4; heading = .pi
        case .stepLeft, .stepRight:
            let phase = cursor.frame - animation.frames.lowerBound
            target = (5...16).contains(phase) ? 1.25 : 0
            heading = side * .pi / 2
            steering = 3
        case .runLeft, .runRight:
            target = 3.1739
            heading = side * .pi / 2
            steering = 4
        case .wallStop: steering = 2
        default: break
        }
        travelOffset = heading
        yaw += turn * steering * (.pi / 8) * dt
        if target == 0 && action != .stepLeft && action != .stepRight {
            speed = 0
            return
        }
        let acceleration: Float = action == .run && speed >= 3.5 ? 0.25 : (target > 3 ? 22.5 : 12)
        speed = speed < target ? min(target, speed + acceleration * dt) : max(target, speed - 24 * dt)
        let start = SIMD2(position.x,position.z)
        let direction = SIMD2(sin(yaw+heading), -cos(yaw+heading))
        let next = collision.move(start, direction * (speed * dt))
        let distance = simd_distance(start, next)
        if distance < speed * dt * 0.15 {
            if action == .run && speed > 2 && !blocked { change(.wallStop) }
            blocked = forward > 0
            speed = 0
        } else if distance > 0.001 {
            blocked = false
        }
        position.x = next.x
        position.z = next.y
    }
}
