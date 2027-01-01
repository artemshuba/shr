import AtomicBase
import SH1Game
import simd

/// The shared lights of Dynamic and Enhanced: the overcast sky of the streets, and the muzzle flash, the lighter and
/// the flashlight while they are on.
@MainActor
final class StreetLights {
    /// Warm powder light, linear RGB.
    private static let flashColor = Vector3(1, 0.72, 0.4)
    /// In metres. The fog hides almost everything beyond it.
    private static let flashRange: Float = 9
    /// In metres. Casters within three radii do not shadow the light, so the barrel does not block it.
    private static let flashRadius: Float = 0.06

    /// A small flame is warmer than powder.
    private static let lighterColor = Vector3(1, 0.62, 0.3)
    private static let lighterIntensity: Float = 5
    /// In metres. The original light reaches about as far.
    private static let lighterRange: Float = 10

    /// The light of the original is nearly white, and the glow drawn around its lamp is yellow. This is between them.
    nonisolated static let lampColor = Vector3(1, 0.93, 0.8)
    /// In metres. The original lights a wall up to about 13 m away, and the ground much less far.
    nonisolated static let beamRange: Float = 15
    /// Half of the bright middle and of the whole cone, in radians. The original lamp is wider, but its light
    /// fades sooner. A narrow beam leaves as much in the dark.
    nonisolated static let beamAngles: (inner: Float, outer: Float) = (.pi / 30, .pi / 3.5)
    /// The same of the soft light around the beam, which reaches almost to Harry's sides.
    private static let spillAngles: (inner: Float, outer: Float) = (0.3, 1.45)
    /// In metres.
    private static let spillRange: Float = 9
    /// See ``FlashlightLook/back``. In metres, and the place from the lamp, along its beam and up.
    private static let backRange: Float = 2
    private static let backPlace = SIMD2<Float>(-1.1, 0.2)

    static let flashIntensity: Float = 5
    /// The sun of the plain Enhanced look, relative to ``LightingMode/dynamic``.
    static let enhancedSun: Float = 1.65
    /// A surface returns this much less of a light from one side than of one from everywhere.
    private static let sideIntensity = Float.pi

    private let sky = Node(name: "Overcast sky")
    private let skyLight: LightComponent?
    private let side = Node(name: "Light from one side")
    private let sideLight = LightComponent(type: .directional, intensity: StreetLights.sideIntensity)
    private let flashNode = Node(name: "Muzzle flash light")
    private let flashLight: LightComponent
    private let lighter = Node(name: "Lighter light")
    private let lighterLight: LightComponent
    private let flashlight = Node(name: "Flashlight light")
    private let flashlightGlow = Node(name: "Flashlight glow")
    private let flashlightSpill = Node(name: "Flashlight spill")
    private let flashlightBack = Node(name: "Flashlight on Harry's back")
    private let beam, spill, glow, back: LightComponent
    var look: FlashlightLook { didSet { glow.range = look.glowRange } }
    private let flashIntensity: Float

    /// - Parameters:
    ///   - sun: The strength of the sky, or `nil` under a roof.
    ///   - flash: The strength of a shot's light.
    init(parent: Node, sun: Float?, flash: Float = StreetLights.flashIntensity, look: FlashlightLook) {
        self.look = look
        flashIntensity = flash
        skyLight = sun.map { LightComponent(type: .directional, intensity: $0, castsShadows: true) }
        if let skyLight { sky.addComponent(skyLight) }
        let direction = LitStreet.towardSky
        sky.lookAt(target: Vector3(-direction.x, -direction.y, -direction.z))

        side.addComponent(sideLight)
        side.isVisible = false

        flashLight = LightComponent(type: .point, color: Self.flashColor)
        flashLight.range = Self.flashRange
        flashLight.sourceRadius = Self.flashRadius
        flashLight.castsShadows = true
        flashNode.addComponent(flashLight)
        flashNode.isVisible = false

        lighterLight = LightComponent(type: .point, color: Self.lighterColor)
        lighterLight.range = Self.lighterRange
        lighterLight.sourceRadius = Self.flashRadius
        lighterLight.castsShadows = true
        lighter.addComponent(lighterLight)
        lighter.isVisible = false

        beam = LightComponent(
            type: .spot, color: Self.lampColor, range: Self.beamRange, castsShadows: true,
            innerConeAngle: Self.beamAngles.inner, outerConeAngle: Self.beamAngles.outer)
        spill = LightComponent(
            type: .spot, color: Self.lampColor, range: Self.spillRange, innerConeAngle: Self.spillAngles.inner,
            outerConeAngle: Self.spillAngles.outer)
        glow = LightComponent(type: .point, color: Self.lampColor, range: look.glowRange)
        back = LightComponent(type: .point, color: Self.lampColor, range: Self.backRange)
        flashlight.addComponent(beam)
        // A node shines with one light.
        flashlightSpill.addComponent(spill)
        flashlightSpill.isVisible = false
        flashlight.addChild(flashlightSpill)
        flashlight.isVisible = false
        flashlightGlow.addComponent(glow)
        flashlightGlow.isVisible = false
        flashlightBack.addComponent(back)
        flashlightBack.isVisible = false
        for node in [sky, side, flashNode, lighter, flashlight, flashlightGlow, flashlightBack] {
            parent.addChild(node)
        }
    }

    /// - Parameter gain: How much of the sky's light is left, in linear RGB.
    func dim(_ gain: SIMD3<Float>) {
        skyLight?.color = Vector3(gain.x, gain.y, gain.z)
    }

    /// The even light that some rooms have by day. It goes through walls as in the original.
    ///
    /// - Parameters:
    ///   - way: Nil for none.
    ///   - color: Relative to the light from everywhere, in linear RGB.
    func shine(_ way: SIMD3<Float>?, color: SIMD3<Float>) {
        side.isVisible = way != nil
        guard let way else { return }

        side.lookAt(target: Vector3(way.x, way.y, way.z))
        sideLight.color = Vector3(color.x, color.y, color.z)
    }

    func remove() {
        sky.removeFromParent()
        side.removeFromParent()
        flashNode.removeFromParent()
        lighter.removeFromParent()
        flashlight.removeFromParent()
        flashlightGlow.removeFromParent()
        flashlightBack.removeFromParent()
    }

    func update(_ effect: CombatEffects.Flash?, origin: SIMD3<Float>) {
        flashNode.isVisible = effect != nil
        guard let effect else { return }

        let center = effect.center - origin
        flashNode.position = Vector3(center.x, center.y, center.z)
        flashLight.intensity = flashIntensity * effect.brightness
    }

    /// - Parameters:
    ///   - motion: The calm place and flicker of the light.
    ///   - share: How far its light has replaced the darkness.
    func updateLighter(_ motion: FlameMotion, share: Float) {
        lighter.isVisible = motion.light != nil
        guard let center = motion.light else { return }

        lighter.position = Vector3(center.x, center.y, center.z)
        lighterLight.intensity = Self.lighterIntensity * share * motion.brightness
    }

    /// - Parameter share: How far the flashlight has come on, from 0 to 1.
    func updateFlashlight(_ lamp: NightStreet.Lamp?, share: Float) {
        flashlight.isVisible = lamp != nil && share > 0
        flashlightGlow.isVisible = flashlight.isVisible
        flashlightSpill.isVisible = flashlight.isVisible && look.spill > 0
        flashlightBack.isVisible = flashlight.isVisible && look.back > 0
        guard let lamp else { return }

        let target = lamp.position + lamp.direction
        flashlight.position = Vector3(lamp.position.x, lamp.position.y, lamp.position.z)
        flashlight.lookAt(target: Vector3(target.x, target.y, target.z))
        func place(_ node: Node, at offset: SIMD2<Float>) {
            let point = lamp.position + lamp.direction * offset.x + [0, offset.y, 0]
            node.position = Vector3(point.x, point.y, point.z)
        }
        place(flashlightGlow, at: look.glowPlace)
        place(flashlightBack, at: Self.backPlace)
        let share = min(share, look.strongest)
        beam.intensity = look.beam * share
        spill.intensity = look.spill * share
        glow.intensity = look.glow * share
        back.intensity = look.back * share
    }

    /// The settings of the lights' shadows.
    static func shadows(_ style: ShadowStyle) -> RendererShadowSettings {
        // The filter radius in texels of the nearest cascade. At 0 Atomic only smooths the edge itself, and ``LitStreet`` narrows it.
        let softness: Float =
            switch style {
            case .soft: 4
            case .hard: 0
            }
        return RendererShadowSettings(strength: 1, softness: softness, cascadeCount: 3)
    }
}
