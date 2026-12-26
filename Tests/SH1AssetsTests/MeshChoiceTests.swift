import Testing
@testable import SH1Assets

/// WorldGfx_MonsterCybilMeshSwap and WorldGfx_CharaMeshSwap.
struct MeshChoiceTests {
    /// `Chara_MonsterCybil` and `Chara_Cybil`
    private static let monster = 24, cybil = 26

    @Test func armedHandTakesTurnsWithTheEmptyOne() throws {
        var choice = try #require(MeshChoice(character: Self.monster))
        #expect(choice.shown == [0, 1, 2, 3])

        choice.change(0x12)
        #expect(choice.shown == [0, 3])
        // Zero leaves a group as it is.
        choice.change(0x01)
        #expect(choice.shown == [0, 2])
        choice.change(0x20)
        #expect(choice.shown == [0, 1, 2])
    }

    @Test func mostPeopleHaveNoSuchParts() {
        #expect(MeshChoice(character: 1) == nil && MeshChoice(character: Self.cybil) != nil)
    }
}
