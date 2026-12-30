import SHRendering

/// Every graphics option of a location. The defaults are the original look.
package struct GraphicsSettings: Equatable {
    package var fog = FogMode.original
    package var lighting = LightingMode.original
    package var shadows = ShadowStyle.soft
    /// Leaves out the original ones, so that equal looks compare equal.
    private var surfaces = [String: String]()
    /// The identifiers of the ones that are on.
    private var mods = Set<String>()

    package init() {}

    /// - Parameter name: One of ``Stage/surfaceNames``.
    /// - Returns: One of ``Stage/looks(of:)``, or `nil` for the original.
    package subscript(surface name: String) -> String? {
        get { surfaces[name] }
        set { surfaces[name] = newValue }
    }

    /// - Parameter id: One of ``Stage/modIDs``.
    package subscript(mod id: String) -> Bool {
        get { mods.contains(id) }
        set {
            if newValue { mods.insert(id) } else { mods.remove(id) }
        }
    }
}
