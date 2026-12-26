import AtomicBase

enum MapEnvironment {
    /// Match the background of the streets at full opacity. Atomic blends fog in linear RGB over radial distance.
    /// - Parameter haste: How much faster than in the street it grows.
    static func openingFog(
        enabled: Bool, under light: OpeningLight = .street, haste: Float = 1
    ) -> RendererFogSettings {
        let rgb = light.linearBackground
        let color = Vector3(rgb.x, rgb.y, rgb.z)
        return RendererFogSettings(
            isEnabled: enabled, color: color, density: 0.125 * haste, startDistance: 0.65)
    }
}
