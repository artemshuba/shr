import AtomicBase
import SH1Assets
import Foundation

struct MapEnvironment {
    let light: Vector3
    let background: Vector3
    let fog: RendererFogSettings

    /// Match the opening background at full opacity. Atomic blends fog in linear RGB over radial distance.
    static func openingFog(enabled: Bool, under light: OpeningLight = .street) -> RendererFogSettings {
        let rgb = light.linearBackground
        let color = Vector3(rgb.x, rgb.y, rgb.z)
        return RendererFogSettings(
            isEnabled: enabled, color: color, density: 0.125 * light.fogDensity, startDistance: 0.65)
    }

    init(location: Location) {
        switch location {
        case .cafe:
            // MAP0_S01 uses THR, field_16 = 1, hence WORLD_ENV_PRESETS[1].
            // Approximate the PS1 texture multipliers in linear light.
            func gain(_ tint: Float) -> Float { pow(1.1 * tint, 2) }
            light = Vector3(gain(0.95), gain(1), gain(1.08))
            // The background expects display RGB. Fog blends in linear RGB.
            background = Vector3(108 / 255, 100 / 255, 116 / 255)
            func linear(_ s: Float) -> Float { pow((s + 0.055) / 1.055, 2.4) }
            let color = Vector3(linear(background.x), linear(background.y), linear(background.z))
            // Fit Atomic's exponential-squared falloff to the PS1 depth ramp
            // in the room. 13.5 m is the ramp length, not its starting point.
            fog = RendererFogSettings(isEnabled: true, color: color, density: 1.65 / 13.5, startDistance: 0.65)
        case .opening:
            let rgb = OpeningFog.background
            background = Vector3(rgb.x, rgb.y, rgb.z)
            light = Vector3(1, 1, 1)
            fog = Self.openingFog(enabled: false)
        case .town:
            light = Vector3(1.44, 1.44, 1.44)
            background = Vector3(0.792, 0.802, 0.815)
            fog = RendererFogSettings(
                isEnabled: true, color: Vector3(0.59, 0.61, 0.63),
                density: 0.045, startDistance: 3)
        case .boilerRoom:
            // NightStreet lights it. No fog hides the end of the room, and the grey of the brightness screen lies over the
            // emptiness around it too.
            light = Vector3(1, 1, 1)
            let rgb = OpeningLight(night: .fire).background
            background = Vector3(rgb.x, rgb.y, rgb.z)
            fog = Self.openingFog(enabled: false)
        }
    }
}
