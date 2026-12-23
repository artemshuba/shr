import AtomicBase
import Metal

/// The sky that a mod gives ``LightingMode/enhanced`` in place of its flat ambient light, background and fog. The other
/// modes ignore it.
@MainActor package struct StreetSky {
    let sunLight: Float
    private let light: MTLTexture
    private let background: Vector3
    private let fog: RendererFogSettings
    private let screen: Node?

    /// - Parameters:
    ///   - light: A cube map of the linear light from every direction. It lights the street and reflects in it.
    ///   - background: The color behind everything, in linear light.
    ///   - fog: The distance fog. The Fog option turns it on and off.
    ///   - sunLight: The strength of the light that casts the shadows, relative to ``LightingMode/dynamic``.
    ///   - screen: Moves with the camera and is hidden without fog.
    package init(
        light: MTLTexture, background: Vector3, fog: RendererFogSettings, sunLight: Float, screen: Node? = nil
    ) {
        self.light = light
        self.background = background
        self.fog = fog
        self.sunLight = sunLight
        self.screen = screen
    }

    func setFog(_ enabled: Bool) { screen?.isVisible = enabled }

    func show(in scene: Scene, camera: Node, renderer: MetalRenderer, fog enabled: Bool) throws {
        try renderer.setEnvironmentCubemap(light, sourceURL: nil)
        renderer.environmentIntensity = 1
        scene.environment.ambientLight = .none
        scene.environment.background = .color(background, colorEncoding: .linear)
        scene.renderSettings.fog = fog
        scene.renderSettings.fog.isEnabled = enabled
        if let screen { camera.addChild(screen) }
        setFog(enabled)
    }

    /// The caller restores the light, background and fog of the scene.
    func hide(from renderer: MetalRenderer) {
        screen?.removeFromParent()
        renderer.setEnvironmentTexture(nil, sourceURL: nil)
    }
}
