import AtomicBase

/// A look that a mod offers for a ``StreetSurface``, beside the original one.
@MainActor package struct SurfaceLook {
    let name: String
    let material: TextureMaterial?

    /// - Parameters:
    ///   - name: Names the choice in the Graphics menu.
    ///   - material: Replaces the shader of the street in ``LightingMode/enhanced``. The other modes then keep the
    ///     original look. With `nil`, the shader draws this look in every mode.
    package init(name: String, material: TextureMaterial? = nil) {
        self.name = name
        self.material = material
    }
}
