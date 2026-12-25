import AtomicBase
import Foundation
import SH1Assets
import SH1Game
import simd

/// The lights of the boiler room in Enhanced: the lamp over the pit and the fire in it. Both cast shadows.
///
/// In the original the fire lights nothing, and the lamp fades with the square of the distance. The engine fades a light
/// more slowly, so short ranges keep the walls dark. The fire is the stronger of the two. Together they light the floor by
/// the pit as brightly as in the original. Their colors and shares are chosen by eye.
@MainActor
final class PitLights {
    /// Triangles of the room by the shadow that they throw.
    struct Parts {
        /// The floor throws none. It has two layers a few millimetres apart. The upper one would throw a shadow on the
        /// lower one that no shadow map can resolve. Nothing under the floor needs its shadow.
        var floor = [MapScene.Corner]()
        var solid = [MapScene.Corner]()
        /// Light passes through the holes of these. In the engine only a standard material throws such a shadow, so
        /// ``PitSurface`` leaves them alone.
        var pierced = [MapScene.Corner]()
    }

    /// The tint of WORLD_ENV_PRESETS[9] in linear light, relative to its red.
    private static let lampColor = Vector3(1, 0.46, 0.33)
    private static let lampIntensity: Float = 18
    /// In metres. The walls are 8 m away and the corners 11 m.
    private static let lampRange: Float = 11
    /// Half of the bright middle and of the whole cone, in radians. The original lights the walls as well.
    private static let lampAngles: (inner: Float, outer: Float) = (.pi / 9, .pi / 2.3)

    private static let fireColor = Vector3(1, 0.44, 0.17)
    private static let fireIntensity: Float = 41
    private static let fireRange: Float = 11
    /// In metres over the middle of the pit, where the flames are thickest.
    private static let fireHeight: Float = 1.4
    /// In metres. Softens the shadows.
    private static let lampRadius: Float = 0.05, fireRadius: Float = 0.2
    /// The summed color of all flames that gives ``fireIntensity``, the mean of a long run.
    private static let meanGlow: Float = 98_400
    /// The power of the flames' color that their light follows. The color keeps within a tenth of the mean, which alone
    /// would hardly show.
    private static let flicker: Float = 2.5
    /// How far from height 0 the layers of the floor lie at most, in metres.
    private static let floorDepth: Float = 1.0 / 64

    /// The light of a shot. The metal of the room is darker than a road, and its fire is bright.
    static let flashIntensity: Float = 20
    /// The light that no lamp gives, in linear RGB.
    static let ambient = SIMD3<Float>(0.066, 0.047, 0.042)

    /// What the lamp gives to smoke right under it, in linear light.
    private static let airColor = SIMD3<Float>(0.13, 0.07, 0.052)

    private let lampNode = Node(name: "Boiler room lamp"), fireNode = Node(name: "Pit fire light")
    private let lamp, fire: LightComponent

    /// - Parameters:
    ///   - place: The lamp in the renderer's space.
    ///   - pit: The middle of the pit in the renderer's space.
    init(parent: Node, lamp place: NightStreet.Lamp, pit: SIMD3<Float>) {
        lamp = LightComponent(
            type: .spot, color: Self.lampColor, range: Self.lampRange, sourceRadius: Self.lampRadius,
            castsShadows: true, innerConeAngle: Self.lampAngles.inner, outerConeAngle: Self.lampAngles.outer)
        lampNode.addComponent(lamp)
        lampNode.position = Vector3(place.position.x, place.position.y, place.position.z)
        let target = place.position + place.direction
        lampNode.lookAt(target: Vector3(target.x, target.y, target.z))

        fire = LightComponent(
            type: .point, color: Self.fireColor, range: Self.fireRange, sourceRadius: Self.fireRadius,
            castsShadows: true)
        fireNode.addComponent(fire)
        fireNode.position = Vector3(pit.x, pit.y + Self.fireHeight, pit.z)
        for node in [lampNode, fireNode] { parent.addChild(node) }
    }

    /// The light of the lamp in the air, in every ``LightingMode``.
    static func air(under lamp: NightStreet.Lamp) -> AirLight.Lamp {
        AirLight.Lamp(position: lamp.position, color: airColor, range: lampRange)
    }

    /// Splits triangles by the shadow that they throw.
    /// - Parameter isMoving: The triangles are of a part that moves in the pit. None of them is the floor.
    static func split(_ corners: [MapScene.Corner], atlas: Atlas, isMoving: Bool = false) -> Parts {
        var parts = Parts()
        for start in stride(from: 0, to: corners.count, by: 3) {
            let triangle = corners[start..<start + 3]
            if !isMoving, triangle.allSatisfy({ abs($0.position.y) <= floorDepth }) {
                parts.floor += triangle
            } else if atlas.hasHoles(around: triangle.map(\.uv)) {
                parts.pierced += triangle
            } else {
                parts.solid += triangle
            }
        }

        return parts
    }

    /// How brightly the flames burn, around 1.
    static func glow(of particles: [FireParticle]) -> Float {
        let sum = particles.reduce(into: 0) { sum, particle in
            if particle.shape != .spark { sum += particle.tint.x + particle.tint.y + particle.tint.z }
        }
        return Float(sum) / meanGlow
    }

    /// The strength of the light and of the new flames, around 1.
    static func strength(of particles: [FireParticle]) -> Float { pow(glow(of: particles), flicker) }

    func remove() {
        lampNode.removeFromParent()
        fireNode.removeFromParent()
    }

    /// - Parameter light: The light of the map in this moment, without the flash of a shot.
    func update(_ light: LightEnvironment, particles: [FireParticle]) {
        lamp.intensity = Self.lampIntensity * Float(light.spot) / Float(LightEnvironment.fire.spot)
        fire.intensity = Self.fireIntensity * Self.strength(of: particles)
    }
}
