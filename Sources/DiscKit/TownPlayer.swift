import simd
import Foundation

/// Unarmed digital controls for the outdoor THR sectors. Yaw zero faces
/// increasing PS1 Z, which is negative Z in the renderer.
public struct TownPlayer: Sendable {
    public enum Action: String, Sendable {
        case idle, walk, run, back, stepLeft, stepRight, runLeft, runRight
        case turnLeft, turnRight, aboutFace, wallStop

        var animation: (frames: ClosedRange<Int>, fps: Double) {
            switch self {
            case .idle: (503...542, 10)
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

    public private(set) var position: SIMD3<Float>
    public private(set) var yaw: Float = 0
    public private(set) var action = Action.idle
    public private(set) var speed: Float = 0
    public private(set) var previous: PoseSample?
    public private(set) var blend: Float = 1
    private var cursor = PlaybackCursor(frame: 503)
    private var remainder = 0.0
    private var elapsed: Float = 0
    private var turnStart: Float = 0
    private var chordHeld = false
    private var blocked = false

    public init(collision: TownCollision) {
        let start = SIMD2<Float>(19.4, -51.5)
        position = [start.x, collision.ground(start) ?? 0, start.y]
    }

    public var sample: PoseSample {
        cursor.sample(range: action.animation.frames, smooth: true, loopBlend: action != .aboutFace && action != .wallStop)
    }

    private mutating func change(_ next: Action) {
        guard action != next else { return }
        previous = sample
        blend = 0
        elapsed = 0
        action = next
        cursor = PlaybackCursor(frame: next.animation.frames.lowerBound)
    }

    public mutating func advance(seconds: Double, keys: Set<Character>, running: Bool, collision: TownCollision) {
        guard seconds.isFinite, seconds > 0 else { return }
        // The run acceleration changes at a speed threshold. A fixed substep
        // keeps the crossing and wall response independent of display refresh.
        let step = 1.0 / 120
        remainder += min(seconds, 0.1)
        while remainder + 1e-10 >= step {
            remainder -= step
            update(Float(step), keys: keys, running: running, collision: collision)
        }
    }

    private mutating func update(_ dt: Float, keys: Set<Character>, running: Bool, collision: TownCollision) {
        func axis(_ a: Character, _ b: Character) -> Float {
            (keys.contains(a) ? 1 : 0) - (keys.contains(b) ? 1 : 0)
        }
        defer {
            // Finish settling on a curb even if input stops mid-step.
            let height = collision.ground([position.x, position.z]) ?? position.y
            position.y += (height - position.y) * min(1, dt * 22)
        }
        let forward = axis("w","s"), side = axis("e","q"), turn = axis("d","a")
        let chord = keys.contains("q") && keys.contains("e")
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
        if blend < 1 {
            blend = min(1, blend + dt * 10)
            if blend == 1 { previous = nil }
        }
        let animation = action.animation
        cursor.advance(seconds: Double(dt), rate: animation.fps, range: animation.frames)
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
