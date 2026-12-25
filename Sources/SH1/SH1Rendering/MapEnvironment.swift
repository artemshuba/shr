import AtomicBase

enum MapEnvironment {
    /// Match the background of the streets at full opacity. Atomic blends fog in linear RGB over radial distance.
    static func openingFog(enabled: Bool, under light: OpeningLight = .street) -> RendererFogSettings {
        let rgb = light.linearBackground
        let color = Vector3(rgb.x, rgb.y, rgb.z)
        return RendererFogSettings(
            isEnabled: enabled, color: color, density: 0.125 * light.fogDensity, startDistance: 0.65)
    }
}
