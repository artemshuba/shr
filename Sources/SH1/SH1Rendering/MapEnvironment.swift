import AtomicBase

enum MapEnvironment {
    /// In metres from the camera.
    static let fogStart: Float = 0.65
    /// Follows the ramp of the original by eye.
    private static let fogDensity: Float = 0.125
    /// How much of the original's fog Enhanced keeps in rooms by day. All of it would hide the lights and shadows.
    private static let roomShare: Float = 0.7
    static let roomFogDensity = fogDensity * roomShare

    /// Match the background of the streets at full opacity. Atomic blends fog in linear RGB over radial distance.
    /// - Parameter haste: How much faster than in the street it grows.
    static func openingFog(
        enabled: Bool, under light: OpeningLight = .street, haste: Float = 1
    ) -> RendererFogSettings {
        let rgb = light.linearBackground
        let color = Vector3(rgb.x, rgb.y, rgb.z)
        return RendererFogSettings(
            isEnabled: enabled, color: color, density: fogDensity * haste, startDistance: fogStart)
    }
}
