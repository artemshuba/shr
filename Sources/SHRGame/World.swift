import DiscKit
import Foundation

/// Physical bindings live in the host. The same controls drive both camera modes.
package enum Control: Sendable, Hashable {
    case forward, backward, left, right, stepLeft, stepRight
}

extension Set where Element == Control {
    func axis(_ positive: Control, _ negative: Control) -> Float {
        (contains(positive) ? 1 : 0) - (contains(negative) ? 1 : 0)
    }
}

package struct CameraPose: Sendable {
    package var position: SIMD3<Float>
    package var yaw, pitch: Float
}

/// A loaded location, independent of the window and render loop.
package struct World: Sendable {
    package let map: MapScene
    package private(set) var camera = CameraPose(position: .zero, yaw: 0, pitch: 0)
    package private(set) var controlling: Bool
    package var visiblePlayer: TownPlayer? { controlling ? player : nil }
    package var defaultFOV: Float { controlling ? 49 : 66 }

    private let collision: TownCollision?
    private var player: TownPlayer?
    private var followPitch: Float = 0.20
    private var trackingHeading = true
    private var lookDelay: Float = 0
    private var cameraDistance: Float = 3.65

    package init(map: MapScene) {
        self.map = map
        collision = map.location == .town ? TownCollision(map: map) : nil
        controlling = collision != nil
        reset()
    }

    package mutating func reset() {
        if controlling, let collision {
            player = TownPlayer(collision: collision)
            startFollowing()
        } else {
            camera = switch map.location {
            case .cafe: CameraPose(position: [3.4, 1.55, -265.9], yaw: 0.08, pitch: 0.12)
            case .town: CameraPose(position: [18.7, 1.65, -51.5], yaw: 0.42, pitch: -0.07)
            }
        }
    }

    package mutating func controlHarry(_ enabled: Bool) {
        guard player != nil, enabled != controlling else { return }
        controlling = enabled
        if enabled { startFollowing() }
    }

    private mutating func startFollowing() {
        guard let player else { return }
        camera.yaw = player.yaw
        followPitch = 0.20
        lookDelay = 0
        trackingHeading = true
        cameraDistance = 3.65
        follow(seconds: 0, turning: false)
    }

    package mutating func look(horizontal: Float, vertical: Float) {
        camera.yaw -= horizontal
        if controlling {
            followPitch = min(1.05, max(-0.15, followPitch + vertical))
            trackingHeading = false
            lookDelay = 1.3
            follow(seconds: 0, turning: false)
        } else {
            camera.pitch = min(1.5, max(-1.5, camera.pitch + vertical))
        }
    }

    package mutating func advance(seconds: Double, controls: Set<Control>, running: Bool) {
        guard seconds.isFinite, seconds > 0 else { return }
        if controlling, let collision {
            player?.advance(seconds: seconds, controls: controls, running: running, collision: collision)
            follow(seconds: Float(min(0.1, seconds)), turning: !controls.isDisjoint(with: [.left, .right]))
        } else {
            let x = controls.axis(.right, .left), z = controls.axis(.forward, .backward)
            let y = controls.axis(.stepRight, .stepLeft)
            let speed: Float = map.location == .town ? 6 : 1.9
            let step = speed * Float(min(0.05, seconds)) / max(1, sqrt(x*x + y*y + z*z))
            let yaw = camera.yaw
            camera.position += SIMD3(x*cos(yaw) + z*sin(yaw), y, x*sin(yaw) - z*cos(yaw)) * step
        }
    }

    private mutating func follow(seconds dt: Float, turning: Bool) {
        guard let player, let collision else { return }
        lookDelay = max(0, lookDelay - dt)
        if lookDelay == 0 && (player.speed > 0 || turning || player.action == .aboutFace) {
            trackingHeading = true
        }
        if trackingHeading {
            let difference = player.yaw - camera.yaw
            camera.yaw += atan2(sin(difference), cos(difference)) * (1 - exp(-9 * dt))
        }
        let target = player.position + SIMD3<Float>(0,1.02,0)
        let limit = collision.boomLength(from: target, yaw: camera.yaw, pitch: followPitch, length: 3.65)
        cameraDistance = min(limit, cameraDistance + dt * 5)
        // Lift the camera at walls. Keep the requested pitch for when space opens up.
        let horizontal = cameraDistance * cos(followPitch)
        let vertical = cameraDistance * sin(followPitch) + max(0, 2.85 - cameraDistance)
        camera.position = target + SIMD3(-sin(camera.yaw)*horizontal, vertical, cos(camera.yaw)*horizontal)
        camera.pitch = atan2(vertical, horizontal)
    }
}
