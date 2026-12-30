import AtomicBase
import SH1Assets
import SH1Rendering

/// A breath of wind on the streets, with a gust now and then that tears leaves from the trees. In the Café 5to2, it
/// carries snow through the broken windows, as part of the Enhanced lighting there.
///
/// Other mods feel it through ``StreetFrame/wind``. The air of the original street never moves.
struct Wind: StreetMod, RoomMod {
    /// The two windows of the café that are open after the Air Screamer has come through one of them.
    private static let brokenWindows = [
        RoomDraft.Opening(from: [0.9, 1.05, -274.85], to: [0.9, 2.05, -273.5]),
        RoomDraft.Opening(from: [0.9, 1.05, -268.35], to: [0.9, 2.05, -267]),
    ]

    let title = "Wind"
    let summary = "Leaves fly in the town. Enhanced: snow in the café."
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

    func draft(in location: Location) -> RoomDraft? {
        guard location == .cafe else { return nil }

        return RoomDraft(mod: id, openings: Self.brokenWindows, direction: [1, 0, 0], while: .brokenWindow)
    }
}
