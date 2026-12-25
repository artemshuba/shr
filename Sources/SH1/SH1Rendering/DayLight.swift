import SH1Assets
import simd

/// The light of a map that is not dark, as its tables and the road of the camera choose it.
package struct DayLight: Equatable, Sendable {
    package let preset: LightPreset
    /// The way of an even light from one side. Zero for none, and nil while it is Harry's flashlight.
    package let sunlight: SIMD3<Float>?

    package init(preset: LightPreset, sunlight: SIMD3<Float>?) {
        self.preset = preset
        self.sunlight = sunlight
    }
}
