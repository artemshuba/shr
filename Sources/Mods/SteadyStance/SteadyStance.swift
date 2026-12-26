import SH1Rendering

/// Keeps Harry's boots still while he stands, and smooths his breathing. On the disc the coarse keys of the idle loop
/// let his soles drift.
struct SteadyStance: StreetMod {
    let title = "Steady Stance"
    let locations = ModLocations.everywhere

    @MainActor func addition(to street: StreetScene) throws -> StreetAddition {
        StreetAddition(playerStyle: { PlantedBoots($0) })
    }
}
