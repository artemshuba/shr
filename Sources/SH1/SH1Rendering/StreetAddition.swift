import AtomicBase
import SH1Assets
import SH1Game

/// What a ``StreetMod`` adds to one location. ``Stage`` shows and hides it.
@MainActor package struct StreetAddition {
    let node: Node?
    let materials, fogMaterials: [ShaderMaterial]
    let layer: SurfaceLayer.Content?
    let sky: StreetSky?
    let wind: ((StreetFrame) -> AirFlow)?
    let update: ((StreetFrame) -> Void)?
    let foliageTexture: TextureAsset?
    let playerStyle: ((CharacterModel) -> (any PoseStyle)?)?
    let replacesGunfire: Bool
    let replacesSpray: Bool
    let startsAnew: Bool

    /// - Parameters:
    ///   - node: The objects.
    ///   - materials: The materials below `node` that follow the street, from ``StreetScene/material(_:image:)``.
    ///   - fogMaterials: The materials below `node` that follow only the fog, from ``StreetScene/material(shader:)``.
    ///   - layer: What the mod's ``StreetMod/surfaceLayer()`` shows here.
    ///   - sky: Replaces the one of ``LightingMode/enhanced``. With several, the mod that is listed first wins.
    ///   - wind: Advances the wind before each frame, for the updates of all mods. With several, the mod that is listed
    ///     first wins.
    ///   - update: Runs before each frame while the option is on.
    ///   - foliageTexture: A square picture of one tree crown, which stands for the one on the disc. With
    ///     several, the mod that is listed first wins.
    ///   - playerStyle: Makes another way to draw Harry's clips, for his model. `nil` keeps those of the disc. With
    ///     several, the mod that is listed first wins.
    ///   - replacesGunfire: Whether the game leaves out its own muzzle flash and the smoke of its weapons meanwhile.
    ///   - replacesSpray: Whether the game leaves out its own spray of blood meanwhile. Stains and pools stay.
    ///   - startsAnew: Whether an addition with an update is made again each time the option is turned on. Otherwise it
    ///     goes on from where it was.
    package init(
        node: Node? = nil, materials: [ShaderMaterial] = [], fogMaterials: [ShaderMaterial] = [],
        layer: SurfaceLayer.Content? = nil, sky: StreetSky? = nil,
        wind: ((StreetFrame) -> AirFlow)? = nil, update: ((StreetFrame) -> Void)? = nil,
        foliageTexture: TextureAsset? = nil, playerStyle: ((CharacterModel) -> (any PoseStyle)?)? = nil,
        replacesGunfire: Bool = false, replacesSpray: Bool = false, startsAnew: Bool = true
    ) {
        self.node = node
        self.materials = materials
        self.fogMaterials = fogMaterials
        self.layer = layer
        self.sky = sky
        self.wind = wind
        self.update = update
        self.foliageTexture = foliageTexture
        self.playerStyle = playerStyle
        self.replacesGunfire = replacesGunfire
        self.replacesSpray = replacesSpray
        self.startsAnew = startsAnew
    }

    func setFog(_ enabled: Bool) {
        for material in materials + fogMaterials { material.parameters.vector0.w = enabled ? 1 : 0 }
    }
}
