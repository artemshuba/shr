import SHRendering

/// Every graphics option of a location. The defaults are the original look.
package struct GraphicsSettings: Equatable {
    package var fog = FogMode.original
    package var lighting = LightingMode.original
    package var shadows = ShadowStyle.soft
    package var enhancedTextures = false
    /// Leaves out the original ones, so that equal looks compare equal.
    private var surfaces = [String: String]()
    /// The titles of the ones that are on.
    private var mods = Set<String>()

    package init() {}

    /// - Parameter name: One of ``Stage/surfaceNames``.
    /// - Returns: One of ``Stage/looks(of:)``, or `nil` for the original.
    package subscript(surface name: String) -> String? {
        get { surfaces[name] }
        set { surfaces[name] = newValue }
    }

    /// - Parameter title: One of ``Stage/modTitles``.
    package subscript(mod title: String) -> Bool {
        get { mods.contains(title) }
        set {
            if newValue { mods.insert(title) } else { mods.remove(title) }
        }
    }
}
