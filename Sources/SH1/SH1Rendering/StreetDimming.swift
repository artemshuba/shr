import simd

/// How the light of the street has changed since the player came there, for the sky of a mod. The alley grows dark
/// and Harry lights his lighter. Both values are factors in linear light and start at one.
package struct StreetDimming: Equatable {
    static let none = StreetDimming(haze: .one, surfaces: .one)

    /// Of the fog color.
    package let haze: SIMD3<Float>
    /// Of the light that a surface returns.
    package let surfaces: SIMD3<Float>
}
