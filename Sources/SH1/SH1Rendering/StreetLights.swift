import AtomicBase
import SH1Game
import simd

/// The shared lights of Dynamic and Enhanced: the overcast sky, and the muzzle flash and the lighter while
/// they are on screen.
@MainActor
final class StreetLights {
    /// Warm powder light, linear RGB.
    private static let flashColor = Vector3(1, 0.72, 0.4)
    private static let flashIntensity: Float = 5
    /// In metres. The fog hides almost everything beyond it.
    private static let flashRange: Float = 9
    /// In metres. Casters within three radii do not shadow the light, so the barrel does not block it.
    private static let flashRadius: Float = 0.06

    /// A small flame is warmer than powder.
    private static let lighterColor = Vector3(1, 0.62, 0.3)
    private static let lighterIntensity: Float = 5
    /// In metres. The original light reaches about as far.
    private static let lighterRange: Float = 10

    /// The sun of the plain Enhanced look, relative to ``LightingMode/dynamic``.
    static let enhancedSun: Float = 1.65

    private let sky = Node(name: "Overcast sky")
    private let skyLight: LightComponent
    private let flash = Node(name: "Muzzle flash light")
    private let flashLight: LightComponent
    private let lighter = Node(name: "Lighter light")
    private let lighterLight: LightComponent

    init(parent: Node, sun: Float) {
        skyLight = LightComponent(type: .directional, intensity: sun)
        skyLight.castsShadows = true
        sky.addComponent(skyLight)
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
        for node in [sky, flash, lighter] { parent.addChild(node) }
    }

    /// - Parameter gain: How much of the sky's light is left, in linear RGB.
    func dim(_ gain: SIMD3<Float>) {
        skyLight.color = Vector3(gain.x, gain.y, gain.z)
    }

    func remove() {
        sky.removeFromParent()
        flash.removeFromParent()
        lighter.removeFromParent()
    }

    func update(_ effect: CombatEffects.Flash?, origin: SIMD3<Float>) {
        flash.isVisible = effect != nil
        guard let effect else { return }

        let center = effect.center - origin
        flash.position = Vector3(center.x, center.y, center.z)
        flashLight.intensity = Self.flashIntensity * effect.brightness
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
