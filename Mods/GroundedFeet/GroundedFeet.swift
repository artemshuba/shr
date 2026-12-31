import SH1Rendering

/// Keeps Harry's boots still while he stands, smooths his breathing and puts his boots on the floor as he moves. On the
/// disc he hangs a few centimetres over the floor, and the coarse keys of the idle loop let his soles drift.
struct GroundedFeet: StreetMod {
    /// The title it had first, by which the choices are saved.
    let id = "Steady Stance"
    let title = "Grounded Feet"
    let summary = "Harry stands on the floor and breathes smoothly."
    let locations = ModLocations.everywhere

    @MainActor func addition(to street: StreetScene) throws -> StreetAddition {
        StreetAddition(playerStyle: { PlantedBoots($0) })
    }
}
