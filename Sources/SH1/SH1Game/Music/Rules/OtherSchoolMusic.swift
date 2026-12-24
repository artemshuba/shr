/// The school of the other world, MAP1_S02 to MAP1_S04.
struct OtherSchoolMusic: MusicRule {
    /// By room. MAP1_S04 of the reference spells the same table out.
    static let rooms = [
        0, 4, 1, 2, 4, 4, 4, 4, 4, 1, 4, 2, 2, 2, 8, 4, 2, 8, 8, 4, 0, 0, 0, 16, 4, 4, 16, 8, 16, 8, 2, 4, 2, 2, 0, 0,
        4, 4, 2, 0, 2, 4,
    ]
    /// Marks on the map of the courtyard: the question mark, and either way of reading the clock tower.
    private static let questionMark = 1202, towerMarks = [1172, 1173]

    func cue(in scene: inout MusicScene) -> MusicCue {
        var flags = MusicFlags(rawValue: Self.rooms[scene.room]), fadeSpeed = MusicCue.fade(0.1)
        switch scene.room {
        case 5 where scene.has(121):
            fadeSpeed = MusicCue.noFade
            if scene.has(96) { flags.insert(.layers(3)) } else { flags = .silence }
        case 7 where !scene.has(98) && scene.has(122):
            fadeSpeed = MusicCue.noFade
            flags = .silence
        case 11: scene.flags.remove(121)
        case 23:
            flags = .silence
            guard scene.has(Self.questionMark) else { break }

            flags = Self.towerMarks.contains(where: scene.has) ? .layers(4) : [.allLayers, .ignoresRadio]
        case 38 where scene.has(100) && !scene.has(107):
            fadeSpeed = MusicCue.fade(0.3)
            flags = .silence
        default: break
        }
        return MusicCue(flags, fadeSpeed: fadeSpeed)
    }
}
