import SH1Rendering
import Testing
@testable import Mods

/// The choices of the player are saved by these. A mod can get another title, but keeps its identifier.
@Test func modsKeepTheirIdentifiers() {
    let ids = [
        "HD Textures": "Enhanced Textures", "Overcast Sky": "Overcast Sky", "Leaves and Litter": "Leaves and Litter",
        "Wind": "Wind", "Bullet Impacts": "Surface Impacts", "Muzzle Flash &  Smoke": "Gunfire",
        "Blood Spray": "Blood", "Grounded Feet": "Steady Stance", "Clean Loading Screen": "Clean Loading Screen",
    ]
    let switches = EnabledMods.switches
    #expect(switches.count == ids.count)
    for mod in switches { #expect(ids[mod.title] == mod.id) }
}
