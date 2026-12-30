import AtomicBase
import SH1Rendering

/// A sky that brightens above the fog, lights the street and reflects in it.
struct OvercastSky: StreetMod {
    let title = "Overcast Sky"
    let summary = "A bright sky above the town."
    let locations = ModLocations.foggyTown
    let needsEnhancedLighting = true

    func registerShaders(on renderer: MetalRenderer) throws { try StreetAir.register(on: renderer) }

    func addition(to street: StreetScene) throws -> StreetAddition {
        StreetAddition(sky: try StreetAtmosphere.sky(device: street.device))
    }
}
