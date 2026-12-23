import AtomicBase

/// What a ``StreetMod`` adds to one location. ``Stage`` shows and hides it.
@MainActor package struct StreetAddition {
    let node: Node?
    let materials: [ShaderMaterial]
    let layer: SurfaceLayer.Content?
    let sky: StreetSky?

    /// - Parameters:
    ///   - node: The objects.
    ///   - materials: The materials below `node` that follow the street, from ``StreetScene/material(_:image:)``.
    ///   - layer: What the mod's ``StreetMod/surfaceLayer()`` shows here.
    ///   - sky: Replaces the one of ``LightingMode/enhanced``. With several, the mod that is listed first wins.
    package init(
        node: Node? = nil, materials: [ShaderMaterial] = [], layer: SurfaceLayer.Content? = nil,
        sky: StreetSky? = nil
    ) {
        self.node = node
        self.materials = materials
        self.layer = layer
        self.sky = sky
    }

    func setFog(_ enabled: Bool) {
        for material in materials { material.parameters.vector0.w = enabled ? 1 : 0 }
    }
}
