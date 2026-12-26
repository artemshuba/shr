import AtomicBase
import SH1Assets
import SH1Rendering

/// A breath of wind on the streets, with a gust now and then that tears leaves from the trees.
///
/// Other mods feel it through ``StreetFrame/wind``. The air of the original street never moves.
struct StreetWind: StreetMod {
    let title = "Wind"
    let locations = ModLocations.foggyTown

    func addition(to street: StreetScene) throws -> StreetAddition {
        let art = LitterArt(papers: [])
        let original = TextureMaterial(
            diffuse: .generated(art.image), lightingEnabled: false, opacityThreshold: 0.4, cullMode: .none)
        let material = street.material(original, image: art.image)
        let leaves = FallingLeaves(
            street.map.foliage?.sprites ?? [],
            litter: LooseLitter(
                FallingLeaves.pieces(), isPlaced: false, art: art, material: material,
                ground: StreetGround(street.map.batches, cell: StreetGround.fineCell), origin: street.origin,
                name: "Falling leaves"))
        var weather = GustyWeather()

        return StreetAddition(
            node: leaves.node, materials: [material],
            wind: { frame in
                let eye = frame.view.eye + street.origin
                weather.advance(to: frame.time, around: [eye.x, eye.z])
                let air = weather
                return { air.velocity(at: $0) }
            },
            update: { leaves.update($0) }, startsAnew: false)
    }
}
