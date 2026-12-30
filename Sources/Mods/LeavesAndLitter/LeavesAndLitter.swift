import AtomicBase
import SH1Rendering

/// Leaves, paper and gutter dirt on the streets. The original streets are bare.
struct LeavesAndLitter: StreetMod {
    let title = "Leaves and Litter"
    let summary = "Leaves, paper and dirt on the town's foggy streets."
    let locations = ModLocations.foggyTown

    /// The silt of ``StreetGutters``.
    func surfaceLayer() throws -> SurfaceLayer? {
        SurfaceLayer(function: "street_silt", source: try ModShader.source("StreetSilt"))
    }

    func addition(to street: StreetScene) throws -> StreetAddition {
        let map = street.map
        let art = LitterArt(papers: try map.disc.map(PaperPicture.all(in:)) ?? [])
        let original = TextureMaterial(
            diffuse: .generated(art.image), lightingEnabled: false, opacityThreshold: 0.4, cullMode: .none)
        let material = street.material(original, image: art.image)

        let gutters = StreetGutters(map.batches)
        let scatter = LitterScatter(map.batches, foliage: map.foliage, gutters: gutters)
        let litter = LooseLitter(
            scatter.pieces, isPlaced: true, art: art, material: material,
            ground: StreetGround(map.batches, cell: StreetGround.fineCell),
            origin: street.origin,
            name: "Street litter")

        return StreetAddition(
            node: litter.node, materials: [material], layer: gutters.layer(origin: street.origin),
            update: { litter.update($0) }, startsAnew: false)
    }
}
