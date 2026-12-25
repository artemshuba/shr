import SH1TestSupport
import Testing
@testable import SH1Assets

/// How the bodies that let light through mix with the picture, and what hangs on a hand instead of a weapon.
@Suite(.needsDisc)
struct CharacterBlendTests {
    /// CHARA_FILE_INFOS: Harry, the Incubus, the Monster Incubator, the ghosts of the child and of the doctor, and a
    /// character that no map brings.
    @Test(
        arguments: [
            (1, BlendMode.additive), (22, .additive), (36, .additive), (35, .additive), (42, .additive), (23, .average),
            (2, .subtractive),
        ])
    func tableNamesTheMode(_ character: Int, mode: BlendMode) throws {
        let code = try #require(try TestDisc.map(.nowhere).story).code
        #expect(code.memory.blendMode(of: character) == mode)
    }

    @Test(arguments: HeldThing.allCases) func heldThingIsOnTheDisc(_ thing: HeldThing) throws {
        #expect(try TestDisc.library().model(of: thing).skin.parts.isEmpty == false)
    }
}
