import simd

/// The water of an area. Each of its faces takes the waves of ``WaterSheet`` out of the light that the lamp leaves on it:
/// func_80059E34, case 1.
package struct MapWater: Sendable {
    package struct Corner: Sendable {
        package let position: SIMD3<Float>
        /// In the picture of the waves.
        package let texel: SIMD2<Float>
    }

    /// The line of the waves on their page in the memory of the PS1, `D_800AFDA4`. The faces name texels of the page.
    static let line = 224

    /// Three for each triangle.
    package let corners: [Corner]
    package let zones: [WaterZone]
    package let sheet: WaterSheet
}
