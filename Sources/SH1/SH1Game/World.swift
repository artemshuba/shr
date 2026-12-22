import SHCore
import SH1Assets
import Foundation

/// A loaded location, independent of the window and render loop.
package struct World: Sendable {
    package let map: MapScene
    package private(set) var camera = CameraPose(position: .zero, yaw: 0, pitch: 0)
    package private(set) var controlling: Bool
    package private(set) var opening: OpeningScene?
    private var clock = SimulationClock(hz: 120)
    package var sceneTime: Double { clock.elapsed }
    package var visiblePlayer: TownPlayer? {
        guard controlling else { return nil }
        return opening?.actor(player) ?? player
    }
    package var defaultFOV: Float {
        guard controlling else { return 66 }
        return PALCamera.fov()
    }

    private let collision: TownCollision
    private var player: TownPlayer
    private var roadCamera: RoadCamera
    private var mouse = CameraLook()
    private var previousStep: (player: TownPlayer, camera: CameraPose)?

    /// Present Harry and the camera on the same clock, one simulation tick
    /// behind wall time. Live mouse input still applies immediately.
    package var presentation: (player: TownPlayer?, camera: CameraPose) {
        guard controlling, opening == nil, let old = previousStep else {
            return (visiblePlayer, camera)
        }
        let t = clock.fraction
        let actor = player.interpolated(from: old.player, fraction: t, step: clock.step)
        let view = old.camera.interpolated(to: roadCamera.pose, fraction: t)
        return (actor, mouse.apply(to: view, player: actor, collision: collision, fraction: t))
    }

    package init(map: MapScene) {
        self.map = map
        roadCamera = RoadCamera(zones: map.cameraZones)
        collision = TownCollision(map: map)
        player = TownPlayer(collision: collision, opening: map.opening)
        controlling = true
        restart()
    }

    private mutating func restart() {
        previousStep = nil
        clock = SimulationClock(hz: 120)
        opening = map.opening.map(OpeningScene.init)
        if let opening { camera = opening.camera }
        else { startFollowing() }
    }

    package mutating func skipOpening() {
        guard opening != nil else { return }
        opening = nil
        startFollowing()
    }

    package mutating func reset() {
        if controlling {
            player = TownPlayer(collision: collision, opening: map.opening)
            restart()
        } else {
            camera = switch map.location {
            case .cafe: CameraPose(position: [3.4, 1.55, -265.9], yaw: 0.08, pitch: 0.12)
            case .opening: CameraPose(position: [-5.5, 1.65, -155.5], yaw: .pi, pitch: 0.1)
            case .town: CameraPose(position: [18.7, 1.65, -51.5], yaw: 0.42, pitch: -0.07)
            }
        }
    }

    package mutating func controlHarry(_ enabled: Bool) {
        guard enabled != controlling else { return }
        skipOpening()
        controlling = enabled
        if enabled { startFollowing() }
    }

    private mutating func startFollowing() {
        roadCamera = RoadCamera(zones: map.cameraZones)
        previousStep = nil
        mouse = CameraLook()
        roadCamera.update(CameraSubject(player), seconds: 0)
        camera = roadCamera.pose
    }

    package mutating func look(horizontal: Float, vertical: Float) {
        guard opening == nil else { return }
        if controlling {
            mouse.drag(horizontal: horizontal, vertical: vertical)
            camera = mouse.apply(to: roadCamera.pose, player: player, collision: collision)
        } else {
            camera.yaw -= horizontal
            camera.pitch = min(1.5, max(-1.5, camera.pitch + vertical))
        }
    }

    package mutating func advance(seconds: Double, controls: Set<Control>, running: Bool) {
        guard seconds.isFinite, seconds > 0 else { return }
        let delta = clock.advance(seconds)
        let dt = Float(clock.step)
        if var shot = opening {
            let finished = shot.advance(delta)
            opening = shot
            if shot.holding {
                for _ in 0..<clock.steps(for: delta) {
                    player.update(dt, controls: [], running: false, collision: collision)
                }
            }
            if finished { skipOpening() }
            else { camera = shot.camera }
            return
        }
        if controlling {
            let farView = controls.contains(.farView)
            for _ in 0..<clock.steps(for: delta) {
                let before = player
                player.update(dt, controls: controls, running: running, collision: collision)
                let subject = CameraSubject(player, turnRate: (player.yaw - before.yaw) / dt)
                let oldView = roadCamera.pose
                let cut = roadCamera.update(subject, seconds: dt, farView: farView)
                previousStep = (before, cut ? roadCamera.pose : oldView)
                mouse.advance(seconds: dt, moving: subject.speed > 0 || subject.turnRate != 0)
            }
            camera = mouse.apply(to: roadCamera.pose, player: player, collision: collision)
        } else {
            let x = controls.axis(.right, .left), z = controls.axis(.forward, .backward)
            let y = controls.axis(.stepRight, .stepLeft)
            let speed: Float = map.location == .cafe ? 1.9 : 6
            let step = speed * Float(min(0.05, delta)) / max(1, sqrt(x*x + y*y + z*z))
            let yaw = camera.yaw
            camera.position += SIMD3(x*cos(yaw) + z*sin(yaw), y, x*sin(yaw) - z*cos(yaw)) * step
        }
    }
}
