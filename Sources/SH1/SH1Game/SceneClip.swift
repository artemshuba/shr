import SH1Assets

/// One animation of a scripted figure, with the sounds that its keys make.
struct SceneClip: Sendable {
    /// Plays once when the clip reaches its key.
    struct Sound: Sendable {
        let key: Int
        let cue: StorySounds.Cue
    }

    /// The keys where the feet land. The second one is looked at first.
    struct Contacts: Sendable {
        let first, second: Int
    }

    /// The `10.0f` of most blends, in parts of the pose a second.
    static let usualBlend = 10.0

    let keys: ClosedRange<Int>
    /// Keys a second. A negative one runs from the last key to the first.
    var rate: Double
    var loops = false
    /// How fast the clip takes over from the pose before it. Nil for one that starts at once.
    var blendRate: Double?
    var sounds: [Sound] = []
    var contacts: Contacts?
    /// Take the place of ``contacts`` as soon as the clip has left the first of them.
    var laterContacts: Contacts?

    /// From the first key to the last.
    var length: Double { Double(keys.count - 1) }
}

/// Harry in MAP0_S01, by the states that the callbacks give to `Event_CharaAnimCmdExecute`.
extension SceneClip {
    /// 77, asleep on the bench.
    static let sleeps = SceneClip(keys: 873...900, rate: 7.8)
    /// 78, he sits up.
    static let wakes = SceneClip(keys: 901...916, rate: 4)
    /// 110, he listens.
    static let sits = SceneClip(keys: 1075...1080, rate: 1, loops: true, blendRate: usualBlend)
    /// 93, he gets up. The second contact is always behind him, which lets his first step sound at once.
    static let rises = SceneClip(
        keys: 1055...1074, rate: 10, blendRate: usualBlend, sounds: [Sound(key: 1061, cue: .rise)],
        contacts: Contacts(first: 1073, second: 0))
    /// 53, the walk of the base animations.
    static let walks = SceneClip(
        keys: 1...23, rate: 22, loops: true, blendRate: 50, contacts: Contacts(first: 18, second: 6))
    /// 71, he turns to Cybil.
    static let turnsBack = SceneClip(keys: 816...826, rate: 18)
    /// 51, he stands.
    static let stands = SceneClip(keys: 1081...1084, rate: 2, loops: true)
    /// 76, he takes the pistol and puts it away.
    static let takesPistol = SceneClip(
        keys: 827...872, rate: 8.7, sounds: [Sound(key: 828, cue: .grip), Sound(key: 860, cue: .pistol)])
    /// 90, he watches Cybil leave.
    static let watches = SceneClip(keys: 815...815, rate: 1)

    /// The idle animation of every map.
    static let idles = SceneClip(keys: HeroStance.frames, rate: 10, loops: true)
    /// 91, he looks up at a sound.
    static let startles = SceneClip(
        keys: 1027...1037, rate: 15, blendRate: usualBlend, contacts: Contacts(first: 1033, second: 1033))
    /// 92, he turns to the radio.
    static let turnsToRadio = SceneClip(
        keys: 1038...1054, rate: 15, blendRate: usualBlend, contacts: Contacts(first: 1047, second: 1047))
    /// 89, he bends over the radio, and the window bursts beside him.
    static let faces = SceneClip(
        keys: 948...1026, rate: 18, contacts: Contacts(first: 953, second: 964),
        laterContacts: Contacts(first: 1022, second: 1025))

    /// The keys of ``takesPistol`` that show the pistol in his hand.
    static let pistolKeys = 827...860
}
