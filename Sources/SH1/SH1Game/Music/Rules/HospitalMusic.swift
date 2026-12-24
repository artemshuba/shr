/// The hospital, MAP3_S00, MAP3_S01 and MAP3_S06.
struct HospitalMusic: MusicRule {
    /// I, P and X.
    private static let mainSong = 16, kaufmannSong = 25, lisaSong = 34
    private static let kaufmannLeft = 295, basementFlag = 197, generatorOn = 211, stairsLockedMark = 1427
    /// Arrows on the map of the second floor.
    private static let arrowMarks = [1552, 1558]
    /// How far into the hall, in Q12.
    private static let hallDepth = MusicCue.fade(143.2)
    /// By room.
    static let rooms = [
        0, 4, 4, 20, 4, 4, 0, 0, 4, 4, 20, 28, 4, 4, 4, 4, 36, 36, 0, 0, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0,
    ]

    func song(in scene: inout MusicScene) -> Int? {
        scene.has(Self.kaufmannLeft) ? Self.mainSong : Self.kaufmannSong
    }

    func cue(in scene: inout MusicScene) -> MusicCue {
        switch scene.song {
        case Self.mainSong: MusicCue(layers(in: scene), fadeSpeed: MusicCue.fade(0.15))
        case Self.kaufmannSong:
            scene.has(Self.kaufmannLeft)
                ? MusicCue([.silence, .ignoresRadio, .ends], fadeSpeed: MusicCue.fade(0.2))
                : MusicCue([.allLayers, .ignoresRadio], fadeSpeed: MusicCue.noFade)
        case Self.lisaSong where !scene.has(Self.stairsLockedMark):
            MusicCue([.silence, .ends], fadeSpeed: MusicCue.noFade)
        case Self.lisaSong:
            scene.has(Self.basementFlag)
                ? MusicCue([.silence, .ends], fadeSpeed: MusicCue.fade(0.2))
                : MusicCue([.allLayers, .ignoresRadio], fadeSpeed: MusicCue.noFade)
        default: MusicCue(.silence, fadeSpeed: MusicCue.fade(0.15))
        }
    }

    private func layers(in scene: MusicScene) -> MusicFlags {
        var flags = MusicFlags(rawValue: Self.rooms[scene.room])
        switch scene.room {
        case 1 where !scene.has(Self.basementFlag):
            flags = scene.position.z > Self.hallDepth ? .layers(1, 2) : .layers(1, 2, 3)
        case 17, 20: if scene.has(Self.generatorOn) { flags.insert(.layers(6)) }
        default: break
        }
        if Self.arrowMarks.allSatisfy(scene.has) { flags.formUnion([.layers(1, 2, 3, 4), .ignoresRadio]) }
        return flags
    }
}
