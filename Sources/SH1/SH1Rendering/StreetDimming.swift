import simd

/// How the light of the street has changed since the player came there, for the sky of a mod. The alley grows dark
/// and Harry lights his lighter. Combat Test has a
/// night. All values are factors, the colors in linear light, and start at one.
package struct StreetDimming: Equatable {
    static let none = StreetDimming(haze: .one, surfaces: .one, sky: .one, fogDensity: 1)

    /// Of the fog color.
    package let haze: SIMD3<Float>
    /// Of the light that a surface returns.
    package let surfaces: SIMD3<Float>
    /// Of the sky overhead.
    package let sky: SIMD3<Float>
    /// Of the density of the fog.
    package let fogDensity: Float
}
