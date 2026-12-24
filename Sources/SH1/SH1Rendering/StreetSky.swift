import AtomicBase
import Metal
import simd

/// The sky that a mod gives ``LightingMode/enhanced`` in place of its flat ambient light, background and fog. The other
/// modes ignore it.
@MainActor package struct StreetSky {
    let sunLight: Float
    private let light: MTLTexture
    private let background: Vector3
    private let fog: RendererFogSettings
    private let screen: Node?
    private let dim: ((StreetDimming) -> Void)?

    /// - Parameters:
    ///   - light: A cube map of the linear light from every direction. It lights the street and reflects in it.
    ///   - background: The color behind everything, in linear light.
    ///   - fog: The distance fog. The Fog option turns it on and off.
    ///   - sunLight: The strength of the light that casts the shadows, relative to ``LightingMode/dynamic``.
    ///   - screen: Moves with the camera and is hidden without fog.
    ///   - dim: Runs when the light of the street changes, and before the sky is shown. The light, background and fog
    ///     follow without it.
    package init(
        light: MTLTexture, background: Vector3, fog: RendererFogSettings, sunLight: Float, screen: Node? = nil,
        dim: ((StreetDimming) -> Void)? = nil
    ) {
        self.light = light
        self.background = background
        self.fog = fog
        self.sunLight = sunLight
        self.screen = screen
        self.dim = dim
    }

    func setFog(_ enabled: Bool) { screen?.isVisible = enabled }

    func show(in scene: Scene, camera: Node, renderer: MetalRenderer, fog enabled: Bool) throws {
        try renderer.setEnvironmentCubemap(light, sourceURL: nil)
        scene.environment.ambientLight = .none
        scene.renderSettings.fog = fog
        scene.renderSettings.fog.isEnabled = enabled
        setDimming(.none, in: scene, renderer: renderer)
        if let screen { camera.addChild(screen) }
        setFog(enabled)
    }

    /// The map of the light stays, and only its strength changes.
    func setDimming(_ dimming: StreetDimming, in scene: Scene, renderer: MetalRenderer) {
        let color = SIMD3(background.x, background.y, background.z) * dimming.haze
        let haze = Vector3(color.x, color.y, color.z)
        scene.environment.background = .color(haze, colorEncoding: .linear)
        scene.renderSettings.fog.color = haze
        scene.renderSettings.fog.density = fog.density * dimming.fogDensity
        renderer.environmentIntensity = simd_dot(dimming.surfaces, OpeningLight.luminance)
        dim?(dimming)
    }

    /// The caller restores the light, background and fog of the scene.
    func hide(from renderer: MetalRenderer) {
        screen?.removeFromParent()
        renderer.setEnvironmentTexture(nil, sourceURL: nil)
        renderer.environmentIntensity = 1
    }
}
