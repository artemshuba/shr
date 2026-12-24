import AtomicBase
import SH1Game
import simd

/// The shared lights of Dynamic and Enhanced: the overcast sky, and the muzzle flash, the lighter and the flashlight
/// while they are on. A room has the flash alone.
@MainActor
final class StreetLights {
    /// Warm powder light, linear RGB.
    private static let flashColor = Vector3(1, 0.72, 0.4)
    private static let flashIntensity: Float = 5
    /// The metal of a boiler room is darker than a road, and its fire is bright.
    private static let roomFlashIntensity: Float = 20
    /// In metres. The fog hides almost everything beyond it.
    private static let flashRange: Float = 9
    /// In metres. Casters within three radii do not shadow the light, so the barrel does not block it.
    private static let flashRadius: Float = 0.06

    /// A small flame is warmer than powder.
    private static let lighterColor = Vector3(1, 0.62, 0.3)
    private static let lighterIntensity: Float = 5
    /// In metres. The original light reaches about as far.
    private static let lighterRange: Float = 10

    /// The tint of the original flashlight, nearly white.
    static let lampColor = Vector3(0.92, 1, 1.12)
    private static let beamIntensity: Float = 7
    /// Standard materials return less of a light than ``LitStreet``.
    private static let enhancedBeamIntensity: Float = 13
    /// In metres. The original lights a wall up to about 13 m away, and the ground much less far.
    nonisolated static let beamRange: Float = 15
    /// Half of the bright middle and of the whole cone, in radians. The original lamp is wider, but its light
    /// fades sooner. A narrow beam leaves as much in the dark.
    nonisolated static let beamAngles: (inner: Float, outer: Float) = (.pi / 30, .pi / 3.5)
    /// What the lit street returns. It comes from behind and above, because the camera sees Harry's back.
    private static let glowIntensity: Float = 1
    private static let enhancedGlowIntensity: Float = 2
    private static let glowRange: Float = 5
    private static let glowPlace = SIMD2<Float>(-1.4, 0.9)

    /// The sun of the plain Enhanced look, relative to ``LightingMode/dynamic``.
    static let enhancedSun: Float = 1.65

    private let sky = Node(name: "Overcast sky")
    private let skyLight: LightComponent
    private let flash = Node(name: "Muzzle flash light")
    private let flashLight: LightComponent
    private let lighter = Node(name: "Lighter light")
    private let lighterLight: LightComponent
    private let flashlight = Node(name: "Flashlight light")
    private let flashlightGlow = Node(name: "Flashlight glow")
    private let beam, glow: LightComponent
    private let isEnhanced: Bool
    private let flashIntensity: Float

    /// - Parameter sun: The strength of the sky, or nil under a roof.
    init(parent: Node, sun: Float?, isEnhanced: Bool) {
        self.isEnhanced = isEnhanced
        flashIntensity = sun == nil ? Self.roomFlashIntensity : Self.flashIntensity
        skyLight = LightComponent(type: .directional, intensity: sun ?? 0)
        skyLight.castsShadows = true
        sky.addComponent(skyLight)
        sky.isVisible = sun != nil
        let direction = LitStreet.towardSky
        sky.lookAt(target: Vector3(-direction.x, -direction.y, -direction.z))

        flashLight = LightComponent(type: .point, color: Self.flashColor)
        flashLight.range = Self.flashRange
        flashLight.sourceRadius = Self.flashRadius
        flashLight.castsShadows = true
        flash.addComponent(flashLight)
        flash.isVisible = false

        lighterLight = LightComponent(type: .point, color: Self.lighterColor)
        lighterLight.range = Self.lighterRange
        lighterLight.sourceRadius = Self.flashRadius
        lighterLight.castsShadows = true
        lighter.addComponent(lighterLight)
        lighter.isVisible = false

        beam = LightComponent(
            type: .spot, color: Self.lampColor, range: Self.beamRange, castsShadows: true,
            innerConeAngle: Self.beamAngles.inner, outerConeAngle: Self.beamAngles.outer)
        glow = LightComponent(type: .point, color: Self.lampColor, range: Self.glowRange)
        flashlight.addComponent(beam)
        flashlight.isVisible = false
        flashlightGlow.addComponent(glow)
        flashlightGlow.isVisible = false
        for node in [sky, flash, lighter, flashlight, flashlightGlow] { parent.addChild(node) }
    }

    /// - Parameter gain: How much of the sky's light is left, in linear RGB.
    func dim(_ gain: SIMD3<Float>) {
        skyLight.color = Vector3(gain.x, gain.y, gain.z)
    }

    func remove() {
        sky.removeFromParent()
        flash.removeFromParent()
        lighter.removeFromParent()
        flashlight.removeFromParent()
        flashlightGlow.removeFromParent()
    }

    func update(_ effect: CombatEffects.Flash?, origin: SIMD3<Float>) {
        flash.isVisible = effect != nil
        guard let effect else { return }

        let center = effect.center - origin
        flash.position = Vector3(center.x, center.y, center.z)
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
        guard let lamp else { return }

        let target = lamp.position + lamp.direction
        flashlight.position = Vector3(lamp.position.x, lamp.position.y, lamp.position.z)
        flashlight.lookAt(target: Vector3(target.x, target.y, target.z))
        let around = lamp.position + lamp.direction * Self.glowPlace.x + [0, Self.glowPlace.y, 0]
        flashlightGlow.position = Vector3(around.x, around.y, around.z)
        beam.intensity = (isEnhanced ? Self.enhancedBeamIntensity : Self.beamIntensity) * share
        glow.intensity = (isEnhanced ? Self.enhancedGlowIntensity : Self.glowIntensity) * share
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
