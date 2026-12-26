import SH1Rendering
import Testing
@testable import Mods

@Test func cleanLoadingScreenHasNoTrail() {
    var style = RunStyle()
    #expect(style.hasTrail)
    CleanLoadingScreen().change(&style)
    #expect(!style.hasTrail)
    #expect(EnabledMods.switches.contains(ModSwitch(CleanLoadingScreen().title)))
}
