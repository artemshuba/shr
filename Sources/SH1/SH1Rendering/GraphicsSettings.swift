import SHRendering

/// Every graphics option of a location. The defaults are the original look.
package struct GraphicsSettings: Equatable {
    package var fog = FogMode.original
    package var lighting = LightingMode.original
    package var shadows = ShadowStyle.soft
    package var overcastSky = false
    package var surfaceImpacts = false
    package var litter = false
    package var enhancedTextures = false
    /// Leaves out the original ones, so that equal looks compare equal.
    private var surfaces = [String: LayeredMaterial.Mode]()

    package init() {}

    /// - Parameter name: One of ``Stage/surfaceNames``.
    package subscript(surface name: String) -> LayeredMaterial.Mode {
        get { surfaces[name] ?? .original }
        set { surfaces[name] = newValue == .original ? nil : newValue }
    }
}
