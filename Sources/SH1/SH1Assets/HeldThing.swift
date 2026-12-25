/// What Harry holds in a scene besides his weapons, by its `e_InventoryItemId`. See WorldGfx_PlayerHeldItemSet.
package enum HeldThing: Int, CaseIterable, Sendable {
    /// `InvItemId_CutscenePhone`, `InvItemId_CutsceneFlauros` and `InvItemId_CutsceneAglaophotis`
    case phone = 164, flauros, aglaophotis
    /// `InvItemId_CutscenePlasticBottle`, `InvItemId_CutsceneBaby` and `InvItemId_CutsceneBloodPack`
    case bottle, baby, bloodPack

    /// HarryBone_LeftHand and HarryBone_RightHand
    private static let leftHand = 6, rightHand = 10

    /// The name of its model and of its picture on the disc.
    var file: String {
        switch self {
        case .phone: "PHONE"
        case .flauros: "FLAUROS"
        case .aglaophotis: "AGLA"
        case .bottle: "BOTL"
        case .baby: "BABY"
        case .bloodPack: "BLOOD"
        }
    }
    /// The joint of Harry that carries it, see WorldGfx_HeldItemDraw.
    var hand: Int { self == .phone ? Self.leftHand : Self.rightHand }
}

extension Library {
    func model(of thing: HeldThing) throws -> CharacterModel {
        let texture = "ITEM/\(thing.file).TIM", motion = "ANIM/HB_BASE.ANM"
        return try CharacterModel(
            name: thing.file, geometry: file("ITEM/\(thing.file).PLM"), texture: file(texture), motion: file(motion),
            texturePath: texture, motionPath: motion, attachment: thing.hand)
    }
}
