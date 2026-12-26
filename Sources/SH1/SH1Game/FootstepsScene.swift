import Foundation
import SH1Assets
import simd

/// MAP0_S00 callbacks 3–5. Positions use renderer coordinates (negative PS1 Z).
struct FootstepsScene: Sendable {
    private enum Phase: Sendable {
        case listen, stop, turn, speak, faceRoute, run, finish
    }

    private let heading: Float
    private var phase = Phase.listen
    private var elapsed = 0
    private var dialogue: Dialogue?
    private let messages: [StoryMessage]
    private var motion: FootstepMotion
    private var soundTimer = 0
    private(set) var playStep = false
    static let source = SIMD2<Float>(-29.5, -128.7)
    var subtitle: String? { phase == .speak ? dialogue?.text : nil }
    var rollout: TextRollout? { phase == .speak ? dialogue?.rollout : nil }

    init?(callback: MapEvent.Callback, track: OpeningTrack, player: TownPlayer) {
        let route: [SIMD2<Float>]
        switch callback {
        case .west:
            heading = .pi
            route = [[-11, -141], [-11.5, -137], [-9, -133], [-10.5, -130], [-14, -129], [-18, -129.5]]
        case .center:
            heading = -3 * .pi / 4
            route = [[-6, -135], [-7, -131], [-11, -128], [-17.5, -129.5]]
        case .east:
            heading = -5 * .pi / 8
            route = [[5, -129], [-6, -128], [-17.5, -129.5]]
        default: return nil
        }
        motion = FootstepMotion(route: route, player: player)
        messages = track.messages
    }

    func skip(player: inout TownPlayer, collision: TownCollision) {
        guard phase != .finish else { return }
        var path = motion
        path.finish(running: phase == .run, player: &player, collision: collision)
    }

    mutating func completeLine() { dialogue?.complete() }

    mutating func advance(_ seconds: Double, raw: Int, player: inout TownPlayer, collision: TownCollision) -> Bool {
        playStep = false
        if simd_distance(player.groundPosition, Self.source) >= 16 {
            soundTimer += raw
            if soundTimer > 3276 {
                soundTimer = 0
                playStep = true
            }
        }
        switch phase {
        case .listen:
            _ = motion.advance(seconds, player: &player, collision: collision)
            elapsed += raw
            if elapsed > 3 * 4096 {
                phase = .stop
                elapsed = 0
            }
        case .stop:
            elapsed += raw
            let stopped = player.speed == 0
            _ = motion.advance(seconds, player: &player, collision: collision)
            if stopped || elapsed > 4096 {
                motion.face(heading)
                phase = .turn
            }
        case .turn:
            if motion.advance(seconds, player: &player, collision: collision) { phase = .speak }
        case .speak:
            player.stage(.idle, seconds: Float(seconds), collision: collision)
            if dialogue == nil {
                dialogue = Dialogue(id: 21)
            } else if dialogue?.poll(raw: raw, messages: messages) == true {
                motion.faceRoute()
                phase = .faceRoute
            }
        case .faceRoute:
            if motion.advance(seconds, player: &player, collision: collision) {
                motion.begin()
                phase = .run
            }
        case .run:
            if motion.advance(seconds, player: &player, collision: collision) {
                player.place(at: player.groundPosition, facing: player.yaw, collision: collision, blendToIdle: true)
                phase = .finish
            }
        case .finish:
            return true
        }
        return false
    }
}

/// Player_PathWaypointExecute, including the approach and final turns.
/// Closest approach depends on tick length. Use nominal PAL cadence for
/// steering, then interpolate the result for the 120 Hz world simulation.
struct FootstepMotion: Sendable {
    private enum Phase: Sendable {
        case brake, face(Int), start, acquire, steer(previousDistance: Int), align, stop, done
    }
    enum Gait: Sendable {
        case walk, run

        var action: TownPlayer.Action { self == .walk ? .walk : .run }
        /// Q12 metres a second.
        var limit: Int { self == .walk ? 5734 : 4 * 4096 }
        /// Q12 metres a second for each of 30 pictures a second.
        var gain: Int { self == .walk ? 1638 : 3072 }
        /// 0.15 m in Q8, or twice as much.
        var arrival: Int { self == .walk ? 38 : 76 }
        /// PAL frames before the legs carry Harry. He leaves for a walk with its second key.
        var delay: Int { self == .walk ? 2 : 0 }
    }

    private struct Sample: Sendable {
        var position: SIMD2<Float>
        var yaw: Int
        var headYaw = 0
        var speed = 0
        var action = TownPlayer.Action.idle
    }

    private let finalHeading: Int
    private let route: [SIMD2<Float>]
    private let gait: Gait
    private var delay = 0
    private var index = 0
    private var phase = Phase.brake
    private var previous, current: Sample
    private var fraction = 1.0
    /// Whether the way follows the first turn without a stop.
    private var startsWalking = false

    // One revolution is 4096 angle units. Delta time and speed are Q12.
    private static let unit = Float.pi / 2048
    private static let tick = 164
    private static let snapAngle = 64  // 5.625°
    private static let lookLimit = 512  // 45°

    private static func scaled(_ perFrame: Int) -> Int { perFrame * tick / 136 }

    private static func bearing(_ offset: SIMD2<Float>) -> Int {
        CombatAngles.angle(Int((offset.x * 4096).rounded()), Int((-offset.y * 4096).rounded())) & 4095
    }

    private func turnTo(_ target: Int) -> Int {
        let delta = target - (current.yaw & 4095)
        if delta >= 2048 { return delta - 4096 }
        if delta <= -2048 { return delta + 4096 }
        return delta
    }

    init(route: [SIMD2<Float>], player: TownPlayer, finalHeading: Int = -1024, gait: Gait = .run) {
        self.gait = gait
        self.finalHeading = finalHeading & 4095
        self.route = route
        current = Sample(position: player.groundPosition, yaw: Int((player.yaw / Self.unit).rounded()))
        current.speed = Int((player.speed * 4096).rounded())
        previous = current
    }

    mutating func face(_ angle: Float) {
        phase = .face(Int((angle / Self.unit).rounded()) & 4095)
        fraction = 1
    }

    /// - Parameter startsWalking: Whether Harry leaves as soon as he faces the first point.
    mutating func faceRoute(startsWalking: Bool = false) {
        self.startsWalking = startsWalking
        phase = .face(Self.bearing(route[0] - current.position))
        fraction = 1
    }

    mutating func begin() {
        phase = .start
        fraction = 1
    }

    mutating func finish(running: Bool, player: inout TownPlayer, collision: TownCollision) {
        // Waiting and turning in place don't change the path. Preserve the
        // incoming stopping distance and any progress already made in the run.
        if !running {
            if case .brake = phase {
                while current.speed > 0 { step(collision) }
            }
            current.yaw = Self.bearing(route[0] - current.position)
            begin()
        }
        for _ in 0..<(25 * 30) {
            step(collision)
            if case .done = phase { break }
        }
        player.place(at: current.position, facing: Float(current.yaw) * Self.unit, collision: collision)
    }

    mutating func advance(_ seconds: Double, player: inout TownPlayer, collision: TownCollision) -> Bool {
        fraction += seconds * 25
        while fraction > 1 + 1e-10 {
            if case .done = phase {
                fraction = 1
                break
            }
            fraction -= 1
            previous = current
            step(collision)
        }
        let t = min(1, Float(fraction))
        let point = previous.position + (current.position - previous.position) * t
        let yaw = (Float(previous.yaw) + Float(current.yaw - previous.yaw) * t) * Self.unit
        let head = (Float(previous.headYaw) + Float(current.headYaw - previous.headYaw) * t) * Self.unit
        let speed = (Float(previous.speed) + Float(current.speed - previous.speed) * t) / 4096
        player.stage(
            current.action, seconds: Float(seconds), turn: (yaw - player.yaw).wrapped,
            headYaw: head, speed: speed, move: point - player.groundPosition, collision: collision)
        if case .done = phase { return fraction >= 1 - 1e-10 }
        return false
    }

    private mutating func step(_ collision: TownCollision) {
        current.headYaw = 0
        switch phase {
        case .brake:
            if current.speed == 0 { return }
        case .start:
            current.action = gait.action
            delay = gait.delay
            phase = .acquire
        case .acquire, .steer:
            // Measure progress against this point, but steer toward the next.
            let offset = current.position - route[index]
            let x = Int(floor(offset.x * 256)), z = Int(floor(-offset.y * 256))
            let distance = CombatRoot.whole(x * x + z * z)
            let aim = route[min(index + 1, route.count - 1)] - current.position
            var delta = turnTo(Self.bearing(aim))
            if case let .steer(last) = phase {
                // The original compares the signed angle to +45 degrees.
                // 2.9° and 22.5° truncate to 32 and 256 before time scaling.
                let limit = Self.scaled(delta < Self.lookLimit ? 32 : 256)
                let turn = abs(delta) < Self.snapAngle ? delta : delta.signum() * limit
                current.yaw += turn
                delta -= turn
                if distance < gait.arrival || (last < distance && index < route.count - 1) {
                    index += 1
                    phase = index == route.count ? .align : .acquire
                } else {
                    phase = .steer(previousDistance: distance)
                }
            } else {
                phase = .steer(previousDistance: distance)
            }
            current.headYaw = min(Self.lookLimit, max(-Self.lookLimit, delta))
        case .face, .align:
            let goal: Int
            // The final waypoint heading owns the shared slot.
            if case let .face(angle) = phase { goal = angle } else { goal = finalHeading }
            let delta = turnTo(goal)
            if abs(delta) < Self.snapAngle {
                current.yaw += delta
                if current.action != gait.action { current.action = .idle }
                if case .face = phase { phase = startsWalking ? .start : .done } else { phase = .stop }
            } else {
                let sign = delta > 0 ? 1 : -1
                current.action = sign > 0 ? .turnRight : .turnLeft
                current.yaw += (sign * 7 * Self.tick) >> 4
                current.headYaw = -sign * 320  // Q12_ANGLE(28.2°)
            }
        case .stop, .done:
            current.action = .idle
            phase = .done
            current.speed = 0
            return
        }

        // PlayerState_RunForward accelerates to 4 m/s, a walk to 1.4 m/s. Turn and reset states
        // brake while still moving along the new facing, without a final snap.
        if current.action == gait.action {
            if delay > 0 { delay -= 1 } else { current.speed = min(gait.limit, current.speed + Self.scaled(gait.gain)) }
        } else {
            current.speed = max(0, current.speed - Self.scaled(1638) * 2)
        }
        let distance = (current.speed * Self.tick) >> 12
        func displacement(_ direction: Double) -> Float {
            Float((distance * Int((direction * 4096).rounded())) >> 12) / 4096
        }
        let heading = Double(current.yaw) * (.pi / 2048)
        let movement = SIMD2(displacement(sin(heading)), -displacement(cos(heading)))
        current.position = collision.moveScripted(current.position, movement)
    }
}
