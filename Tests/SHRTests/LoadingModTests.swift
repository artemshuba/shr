import Mods
import SH1Rendering
import Testing
@testable import SHR

/// The loading screen is that of the original until the player turns a mod on, also by way of the preset.
@MainActor @Test func loadingScreenHasTheLookOfTheMods() throws {
    let session = Session(defaults: MemoryDefaults(), isMuted: true, saveFile: .temporary)
    let title = try #require(EnabledMods.loading.first).title, original = RunStyle()
    #expect(session.runStyle == original)

    session.setMod(title, isOn: true)
    #expect(session.runStyle != original)
    session.choose(.original)
    #expect(session.runStyle == original)
    session.choose(.enhanced)
    #expect(session.runStyle != original)
    session.setMod(title, isOn: false)
    #expect(session.runStyle == original)
}
