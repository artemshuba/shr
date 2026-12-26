import AtomicBase
import SH1Assets
import SH1Game
import simd

/// The lights of the last room in Enhanced: the lamp of the map, the glow around the boss, the flicker of its lightning
/// and the fire on the ground.
///
/// In the original only the lamp lights the room. The engine fades a light more slowly, so its range keeps the far walls
/// dark. The colors and shares are chosen by eye.
@MainActor
final class NowhereLights {
    /// The middle of the room on the map, where the renderer has its origin.
    static let middle = SIMD3<Float>(140, 0, 100)
    /// The light that no lamp gives, in linear RGB.
    static let ambient = SIMD3<Float>(0.045, 0.026, 0.026)

    /// The tint of WORLD_ENV_PRESETS[18] in linear light, relative to its red.
    private static let lampColor = Vector3(1, 0.46, 0.46)
    private static let lampIntensity: Float = 16
    /// In metres. The walls are 12 m from the middle.
    private static let lampRange: Float = 15
    /// Half of the bright middle and of the whole cone, in radians.
    private static let lampAngles: (inner: Float, outer: Float) = (.pi / 9, .pi / 2.3)
    /// What the lamp gives to smoke right in front of it, in linear light.
    private static let airColor = SIMD3<Float>(0.13, 0.06, 0.06)

    /// The color of the halo in linear light, relative to its red.
    private static let glowColor = Vector3(1, 0.61, 0.33)
    private static let glowIntensity: Float = 9
    private static let glowRange: Float = 9
    /// The brightness of the halo in the fight, Q12. The light has its whole strength there.
    private static let glowBrightness: Float = 4915

    private static let boltColor = Vector3(0.42, 0.55, 1)
    private static let boltRange: Float = 8
    /// The light of so many pieces of lightning at their brightest, and the most that all of them give.
    private static let boltIntensity: Float = 1.2, boltLimit: Float = 14
    private static let boltBrightness: Float = 192
    /// The fire of the last scene. Only some of the flames have a light of their own.
    private static let flameCount = 6
    private static let flameColor = Vector3(1, 0.36, 0.1)
    private static let flameRange: Float = 5, flameIntensity: Float = 16
    /// The light of the brightest flame, 8 bits, and how high its middle is in metres.
    private static let flameBrightness: Float = 128, flameHeight: Float = 0.4
    /// A flame that is farther away than this from where it was is another one. Metres
    private static let flameStride: Float = 0.5
    /// How much closer to its strength a light comes on every picture.
    private static let flameEasing: Float = 0.12
    /// In metres. Softens the shadows.
    private static let lampRadius: Float = 0.05, glowRadius: Float = 0.3

    private let lampNode = Node(name: "Nowhere lamp"), glowNode = Node(name: "Boss glow")
    private let boltNode = Node(name: "Lightning light")
    private let lamp, glow, bolt: LightComponent
    private let flames: [(node: Node, light: LightComponent)]
    /// The flames that have the lights, on the map.
    private var burning = [LightningPicture.Flame?](repeating: nil, count: flameCount)

    init(parent: Node) {
        lamp = LightComponent(
            type: .spot, color: Self.lampColor, range: Self.lampRange, sourceRadius: Self.lampRadius,
            castsShadows: true, innerConeAngle: Self.lampAngles.inner, outerConeAngle: Self.lampAngles.outer)
        glow = LightComponent(
            type: .point, color: Self.glowColor, range: Self.glowRange, sourceRadius: Self.glowRadius,
            castsShadows: true)
        bolt = LightComponent(type: .point, color: Self.boltColor, range: Self.boltRange)
        flames = (0..<Self.flameCount).map { index in
            (
                Node(name: "Fallen fire \(index)"),
                LightComponent(type: .point, color: Self.flameColor, range: Self.flameRange)
            )
        }
        for (node, light) in [(lampNode, lamp), (glowNode, glow), (boltNode, bolt)] + flames {
            light.intensity = 0
            node.addComponent(light)
            parent.addChild(node)
        }
    }

    /// The light of the lamp in the air, in every ``LightingMode``.
    static func air(under lamp: NightStreet.Lamp) -> AirLight.Lamp {
        AirLight.Lamp(position: lamp.position, color: airColor, range: lampRange)
    }

    func remove() {
        for node in [lampNode, glowNode, boltNode] + flames.map(\.node) { node.removeFromParent() }
    }

    /// - Parameters:
    ///   - light: The light of the map in this moment, without the flash of a shot.
    ///   - place: The lamp in the renderer's space.
    ///   - origin: The renderer's origin on the map.
    func update(
        _ light: LightEnvironment, lamp place: NightStreet.Lamp, lightning: LightningPicture?, halo: [HaloCone],
        origin: SIMD3<Float>
    ) {
        lamp.intensity = Self.lampIntensity * Float(light.spot) / Float(LightEnvironment.nowhere.spot)
        lampNode.position = Vector3(place.position.x, place.position.y, place.position.z)
        let target = place.position + place.direction
        lampNode.lookAt(target: Vector3(target.x, target.y, target.z))

        if let cone = halo.first {
            let middle = (cone.near + cone.far) / 2 - origin
            glowNode.position = Vector3(middle.x, middle.y, middle.z)
            glow.intensity = Self.glowIntensity * Float(cone.brightness) / Self.glowBrightness
        } else {
            glow.intensity = 0
        }

        updateBolts(lightning?.pieces ?? [], origin: origin)
        updateFlames(lightning?.flames ?? [], origin: origin)
    }

    /// A light stays with its flame until that has burnt down, and then goes over to another one.
    private func updateFlames(_ fires: [LightningPicture.Flame], origin: SIMD3<Float>) {
        for (index, flame) in flames.enumerated() {
            let last = burning[index]
            let fire = fires.first { fire in
                last.map { $0.slot == fire.slot && simd_distance($0.position, fire.position) < Self.flameStride }
                    ?? false
            }
            let goal = Self.flameIntensity * Float(fire?.light ?? 0) / Self.flameBrightness
            flame.light.intensity += (goal - flame.light.intensity) * Self.flameEasing
            if let fire {
                burning[index] = fire
                Self.move(flame.node, to: fire.position - origin)
            }
            guard fire == nil, flame.light.intensity < 0.01 else { continue }

            flame.light.intensity = 0
            let taken = Set(burning.compactMap { $0?.slot })
            burning[index] = fires.last { !taken.contains($0.slot) }
            burning[index].map { Self.move(flame.node, to: $0.position - origin) }
        }
    }

    private static func move(_ node: Node, to place: SIMD3<Float>) {
        node.position = Vector3(place.x, place.y + flameHeight, place.z)
    }

    /// One light stands for all of them, in the middle of what is bright.
    private func updateBolts(_ pieces: [LightningPicture.Piece], origin: SIMD3<Float>) {
        var sum = SIMD3<Float>.zero, weight: Float = 0
        for piece in pieces {
            let share = Float(piece.light) / Self.boltBrightness
            sum += piece.corners.reduce(.zero, +) / Float(piece.corners.count) * share
            weight += share
        }
        bolt.intensity = min(weight * Self.boltIntensity, Self.boltLimit)
        guard weight > 0 else { return }

        let middle = sum / weight - origin
        boltNode.position = Vector3(middle.x, middle.y, middle.z)
    }
}
