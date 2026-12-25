import SH1Assets

/// Harry in `func_800E3244` of MAP6_S04, by the states that the scene gives to `Event_CharaAnimCmdExecute`.
extension SceneClip {
    typealias RescueKeys = CarouselRescue.HeroFrames

    /// 170, he takes out the bottle. Its cap comes off.
    static let drawsBottle = SceneClip(
        keys: RescueKeys.draws, rate: 10, blendRate: usualBlend, sounds: [Sound(key: 1418, cue: .bottle)])
    /// 185, he empties it over her.
    static let pours = SceneClip(keys: RescueKeys.pours, rate: 10, contacts: Contacts(first: 1401, second: 1385))
    /// 160, he steps back.
    static let retreats = SceneClip(
        keys: RescueKeys.retreats, rate: 10, contacts: Contacts(first: 1168, second: 1159),
        laterContacts: Contacts(first: 1168, second: 1181))
    /// 163, he comes closer.
    static let approaches = SceneClip(keys: RescueKeys.approaches, rate: 10)
    /// 151, he stamps on the parasite twice.
    static let stamps = SceneClip(
        keys: RescueKeys.stamps, rate: 10, blendRate: usualBlend,
        sounds: [Sound(key: 1113, cue: .stamp), Sound(key: 1117, cue: .stamp)],
        contacts: Contacts(first: 1122, second: 1122))
    /// 161, he runs to Cybil and kneels down.
    static let kneels = SceneClip(keys: RescueKeys.kneels, rate: 10, contacts: Contacts(first: 1231, second: 1229))
    /// 189, he holds her.
    static let holds = SceneClip(keys: RescueKeys.holds, rate: 5, loops: true)

    /// WorldGfx_PlayerHeldItemSet shows the bottle in his hand before this key of ``drawsBottle``.
    static let bottleEnd = 1417
}
