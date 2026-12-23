import AtomicBase

/// What a ``StreetMod`` adds to one location. ``Stage`` shows and hides it.
@MainActor package struct StreetAddition {
    let node: Node
    let materials: [ShaderMaterial]
    let layer: SurfaceLayer.Content?

    /// - Parameters:
    ///   - node: The objects.
    ///   - materials: The materials below `node` that follow the street, from ``StreetScene/material(_:image:)``.
    ///   - layer: What the mod's ``StreetMod/surfaceLayer()`` shows here.
    package init(node: Node, materials: [ShaderMaterial], layer: SurfaceLayer.Content? = nil) {
        self.node = node
        self.materials = materials
        self.layer = layer
    }

    func setFog(_ enabled: Bool) {
        for material in materials { material.parameters.vector0.w = enabled ? 1 : 0 }
    }
}
