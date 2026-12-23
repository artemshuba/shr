import Foundation
import SHCore
import SH1Assets
import simd

private func framing(_ eye: SIMD3<Float>, toward point: SIMD3<Float>) -> CameraPose {
    let v = point - eye
    return CameraPose(position: eye, yaw: atan2(v.x, -v.z), pitch: atan2(-v.y, hypot(v.x, v.z)))
}

/// MAP0_S00 Map_WorldObjectsUpdate, after event dispatch and before the camera.
/// Both speed accumulators start at zero in the English overlay.
struct CherylPursuit: Sendable {
    private var streetSpeed = 0
    private var alleySpeed = 0
    private(set) var camera: CameraPose?
    private(set) var contact: Float?
    private(set) var exitSound: Float?

    static func speed(_ previous: Int, projected: Int, bonus: Int, raw: Int) -> Int {
        let base = 7372  // Q12(1.8)
        if projected > base { return projected + bonus }
        if previous > base { return max(base, previous - raw / 2) }
        return min(base, previous + raw / 2)
    }

    private static func distance(_ delta: SIMD2<Float>) -> Int {
        let x = floor(delta.x * 64), z = floor(-delta.y * 64)
        return Int(sqrt(x * x + z * z)) << 6
    }

    // Vw_AabbVisibleInScreenCheck, using the PAL logical screen even on a
    // widescreen monitor. Project all eight corners before testing the bounds.
    static func visible(_ point: SIMD3<Float>, from eye: CameraPose, projection: Float) -> Bool {
        let right = SIMD3(cos(eye.yaw), 0, sin(eye.yaw))
        let forward = SIMD3(sin(eye.yaw) * cos(eye.pitch), -sin(eye.pitch), -cos(eye.yaw) * cos(eye.pitch))
        let up = simd_cross(right, forward)
        var low = SIMD2<Float>(repeating: .infinity), high = -low
        for i in 0..<8 {
            let d = point - eye.position + SIMD3(i & 1 == 0 ? -1 : 1, i & 2 == 0 ? 0 : 1.5, i & 4 == 0 ? -1 : 1)
            let depth = simd_dot(d, forward)
            guard depth >= 1 / 64 && depth < 256 else { continue }
            let xy = SIMD2(simd_dot(d, right), simd_dot(d, up)) * (projection / depth)
            low = simd_min(low, xy)
            high = simd_max(high, xy)
        }
        return high.x >= -162 && low.x <= 162 && high.y >= -129 && low.y <= 129
    }

    static func alleyView(_ point: SIMD2<Float>, yaw: Float) -> CameraPose? {
        let x = point.x, z = point.y
        if z > -48 && x > -59 {
            return framing([-60.55, 0.51, -47.63], toward: [-56.91, 1.26, -46.14])
        }
        guard z > -100 || (z > -121 && x < -58) else { return nil }
        let c = cos(yaw)
        return framing(
            [min(-61.5, max(-63.5, x)), 1.8 - 0.2 * c, z - (2 * c + 4)],
            toward: [x, 0.7, z + 5])
    }

    mutating func update(
        raw: Int, player: TownPlayer, child: inout OpeningCheryl?,
        events: inout EventDispatcher, eye: CameraPose, projection: Float,
        collision: TownCollision
    ) {
        contact = nil
        exitSound = nil
        camera = nil
        guard events.flags.contains(4), !events.flags.contains(13) else { return }
        let p = player.groundPosition
        if events.flags.contains(8) { camera = Self.alleyView(p, yaw: player.yaw) }
        guard !events.flags.contains(11) else { return }
        func pan(_ point: SIMD2<Float>) -> Float {
            sin((point - SIMD2(eye.position.x, eye.position.z)).yaw - eye.yaw)
        }
        let speed = Int(player.speed * 4096)
        func component(_ angle: Float) -> Int {
            (speed * Int((cos(angle) * 4096).rounded())) >> 12
        }
        // The original parks the actor at X/Z = 1/4096 while out of sight.
        let point = child.map { SIMD2($0.position.x, $0.position.z) } ?? [1 / 4096, -1 / 4096]
        let ahead = Self.distance(point - p + [0, 2])
        if !events.flags.contains(6) {
            events.setFlag(5)
            let delta = point - SIMD2(eye.position.x, eye.position.z)
            guard let actor = child, Self.distance(delta) <= 67584, point.x >= -58,
                Self.visible(actor.position, from: eye, projection: projection)
            else {
                child = nil
                events.setFlag(6)
                return
            }
            // func_800DC33C compares the two bearings, including the offset
            // aim at Z=106, while the actual path ends at Z=108.
            let toward = component((point - p).yaw - player.travelHeading)
            let onward = component((SIMD2(-62, -106) - p).yaw - player.travelHeading)
            streetSpeed = Self.speed(streetSpeed, projected: max(toward, onward), bonus: 3686, raw: raw)
            if child?.follow(
                to: [-62, -108], heading: 2048, speed: streetSpeed,
                raw: raw, collision: collision
            ).step == true {
                contact = pan(point)
            }
        } else if !events.flags.contains(9) {
            guard events.flags.contains(7) else { return }
            guard let actor = child, ahead <= 59392, point.y <= -49,
                Self.visible(actor.position, from: eye, projection: projection)
            else {
                child = nil
                events.setFlag(9)
                return
            }
            alleySpeed = Self.speed(
                alleySpeed, projected: component(player.travelHeading + .pi),
                bonus: 2457, raw: raw)
            if child?.follow(
                to: [-62, -49], heading: 2048, speed: alleySpeed,
                raw: raw, collision: collision
            ).step == true {
                contact = pan(point)
            }
        } else if !events.flags.contains(10) {
            // func_800DC8D8 computes the distance before placing Cheryl.
            if child == nil { child = OpeningCheryl(collision: collision) }
            child?.place(at: [-61, -48], heading: 1024, collision: collision)
            if ahead < 60620 { events.setFlag(10) }
        } else {
            if child?.follow(
                to: [-57, -47], heading: 1024, speed: 7372,
                raw: raw, collision: collision
            ).step == true {
                contact = pan(point)
            }
            if let actor = child, actor.position.x > -58 {
                events.setFlag(11)
                child = nil
                exitSound = pan([-57, -47])
            }
        }
    }
}

/// MAP0_S00 slots 7–12 share the stop gate and a single player waypoint.
struct PursuitScene: Sendable {
    private let route: MapEvent.Callback
    private let prompt: String
    private var steps = EventSteps()
    private var motion: FootstepMotion?
    private var facing = false
    private var target = SIMD2<Float>.zero
    private(set) var camera: CameraPose?
    private(set) var subtitle: String?
    var cinematic: Bool { route == .alley || route == .sideAlley }
    var slow: Bool { route == .sideAlley && (3...5).contains(steps.main) }

    init(_ route: MapEvent.Callback, prompt: String) {
        self.route = route
        self.prompt = prompt
    }

    private mutating func stop(raw: Int, player: inout TownPlayer, collision: TownCollision) {
        if player.speed == 0 { steps.increment() } else { steps.wait(4096, raw: raw) }
        player.update(Float(raw) / 4096, controls: [], running: false, collision: collision)
    }

    private mutating func path(
        to point: SIMD2<Float>?, heading: Int, dt: Double,
        player: inout TownPlayer, collision: TownCollision
    ) {
        if motion == nil {
            motion = FootstepMotion(route: [point ?? player.groundPosition], player: player, finalHeading: heading)
            facing = point != nil && point != player.groundPosition
            if facing { motion?.faceRoute() } else { motion?.face(Float(heading) * .pi / 2048) }
        }
        guard motion?.advance(dt, player: &player, collision: collision) == true else { return }
        if facing {
            facing = false
            motion?.beginRun()
        } else {
            motion = nil
            player.place(at: player.groundPosition, facing: player.yaw, collision: collision, blendToIdle: true)
            steps.increment()
        }
    }

    mutating func tick(
        raw: Int, confirm: Bool, player: inout TownPlayer, child: inout OpeningCheryl?,
        events: inout EventDispatcher, collision: TownCollision
    ) -> Bool {
        let dt = Double(slow ? raw / 2 : raw) / 4096
        let p = player.groundPosition
        if !cinematic {
            let offset: SIMD2<Float>
            let heading: Int
            switch route {
            case .redirectSouth: (offset, heading) = ([0, 1], 2048)
            case .redirectEast: (offset, heading) = ([1, 0], 1024)
            case .redirectWest: (offset, heading) = ([-1, 0], -1024)
            case .redirectDiagonal: (offset, heading) = ([2867 / 4096, 2867 / 4096], 1536)
            default: preconditionFailure("Expected a redirect")
            }
            switch steps.main {
            case 0:
                target = p + offset
                steps.increment()
                fallthrough
            case 1:
                player.update(Float(dt), controls: [], running: false, collision: collision)
                steps.wait(1228, raw: raw)
            case 2:
                stop(raw: raw, player: &player, collision: collision)
            case 3:
                player.stage(.idle, seconds: Float(dt), collision: collision)
                if confirm && subtitle != nil {
                    subtitle = nil
                    steps.increment()
                } else {
                    subtitle = prompt
                }
            case 4:
                path(to: target, heading: heading, dt: dt, player: &player, collision: collision)
            default: return true
            }
            return false
        }

        if steps.main == 0 {
            if child == nil { child = OpeningCheryl(collision: collision) }
            child?.place(at: [-62, p.y + (route == .alley ? 19 : 9)], heading: 2048, collision: collision)
            if route == .sideAlley {
                camera = framing([-62, 2.24, -117], toward: [-62, 0.7, -104])
                target = [-60.5, p.y]
            }
            steps.increment()
        }
        if steps.main == 1 {
            stop(raw: raw, player: &player, collision: collision)
            return false
        }
        if route == .sideAlley {
            switch steps.main {
            case 2: path(to: target, heading: -1024, dt: dt, player: &player, collision: collision)
            case 3, 5:
                player.stage(.idle, seconds: Float(dt), collision: collision)
                steps.wait(steps.main == 3 ? 3276 : 4096, raw: raw)
            case 4:
                events.setFlag(8)
                path(to: nil, heading: -1536, dt: dt, player: &player, collision: collision)
            default:
                events.setFlag(7)
                return true
            }
        } else {
            switch steps.main {
            case 2:
                let origin = player.position
                camera = framing(origin + [0.24, 4.06, 5], toward: origin + [-0.72, 2.11, 1.63])
                steps.increment()
                fallthrough
            case 3:
                path(to: nil, heading: 2048, dt: dt, player: &player, collision: collision)
            case 4:
                player.stage(.idle, seconds: Float(dt), collision: collision)
                target = [-62, p.y + 10]
                steps.wait(4096, raw: raw)
            case 5:
                // The path continues across the wait boundary.
                path(to: target, heading: 2048, dt: dt, player: &player, collision: collision)
                steps.wait(4096, raw: raw)
            case 6:
                let c = cos(player.yaw)
                camera = framing(
                    [-62, 1.84 - 0.6 * c, max(-130, p.y - (2 * c + 4))],
                    toward: [p.x, 0.7, p.y + 5])
                path(to: target, heading: 2048, dt: dt, player: &player, collision: collision)
            default:
                events.setFlag(7)
                events.setFlag(8)
                return true
            }
        }
        return false
    }
}
