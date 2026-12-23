import AtomicBase

/// What a ``StreetMod`` adds to one location. ``Stage`` shows and hides it.
@MainActor package struct StreetAddition {
    let node: Node?
    let materials, fogMaterials: [ShaderMaterial]
    let layer: SurfaceLayer.Content?
    let sky: StreetSky?
    let update: ((StreetFrame) -> Void)?

    /// - Parameters:
    ///   - node: The objects.
    ///   - materials: The materials below `node` that follow the street, from ``StreetScene/material(_:image:)``.
    ///   - fogMaterials: The materials below `node` that follow only the fog, from ``StreetScene/material(shader:)``.
    ///   - layer: What the mod's ``StreetMod/surfaceLayer()`` shows here.
    ///   - sky: Replaces the one of ``LightingMode/enhanced``. With several, the mod that is listed first wins.
    ///   - update: Runs before each frame while the option is on.
    package init(
        node: Node? = nil, materials: [ShaderMaterial] = [], fogMaterials: [ShaderMaterial] = [],
        layer: SurfaceLayer.Content? = nil, sky: StreetSky? = nil, update: ((StreetFrame) -> Void)? = nil
    ) {
        self.node = node
        self.materials = materials
        self.fogMaterials = fogMaterials
        self.layer = layer
        self.sky = sky
        self.update = update
    }

    func setFog(_ enabled: Bool) {
        for material in materials + fogMaterials { material.parameters.vector0.w = enabled ? 1 : 0 }
    }
}
