import SH1Assets

/// Those of the scenes after the fight with the Incubus, by their states in the original.
extension SceneClip {
    private typealias Harry = IncubusFinale.HarryKeys
    private typealias Woman = IncubusFinale.WomanKeys

    /// 51, he stands.
    static let harryWaits = SceneClip(keys: IncubatorFinale.waiting, rate: 2, loops: true, blendRate: 3)
    /// 174
    static let harryLooks = SceneClip(keys: Harry.looks, rate: 10, loops: true)
    /// 176
    static let harryRuns = SceneClip(
        keys: Harry.runs, rate: 20, loops: true, blendRate: usualBlend,
        contacts: Contacts(first: Harry.runs.lowerBound + 8, second: Harry.runs.lowerBound + 19))
    /// 179
    static let harryTakes = SceneClip(
        keys: Harry.takes, rate: 10, blendRate: usualBlend,
        contacts: Contacts(first: Harry.takes.lowerBound + 8, second: Harry.takes.lowerBound + 44))
    /// 180
    static let harryHolds = SceneClip(keys: Harry.holds, rate: 10, loops: true, blendRate: usualBlend)
    /// 181
    static let harryLeaves = SceneClip(keys: Harry.leaves, rate: 10)
    /// 182
    static let harryFaces = SceneClip(keys: Harry.faces, rate: 10, loops: true)
    /// 183
    static let harryRecoils = SceneClip(
        keys: Harry.recoils, rate: 10,
        contacts: Contacts(first: Harry.recoils.lowerBound + 11, second: Harry.recoils.lowerBound + 38))

    /// 2, 3 and 4
    static let womanBears = SceneClip(keys: Woman.bears, rate: 10)
    static let womanGives = SceneClip(keys: Woman.gives, rate: 10)
    static let womanFalls = SceneClip(keys: Woman.falls, rate: 10)
    /// 6 and 7
    static let womanAppears = SceneClip(keys: Woman.appears, rate: 10, blendRate: usualBlend)
    static let womanKneels = SceneClip(keys: Woman.kneels, rate: 10, loops: true, blendRate: usualBlend)
    /// 8 and 9
    static let womanPoints = SceneClip(keys: Woman.points, rate: 10)
    static let womanWaits = SceneClip(keys: Woman.waits, rate: 10, loops: true, blendRate: usualBlend)
    /// 11
    static let womanLies = SceneClip(keys: Woman.lies, rate: 0)

    /// 21
    static let kaufmannComes = SceneClip(keys: IncubusFinale.kaufmannKeys, rate: 10, blendRate: usualBlend)
}
