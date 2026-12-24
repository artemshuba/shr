/// The hospital of the other world, MAP3_S02 to MAP3_S05 and MAP4_S04.
struct OtherHospitalMusic: MusicRule {
    /// D2, A2, U and V.
    private static let arrivalSong = 8, mainSong = 2, lisaSong = 31, returnSong = 32
    /// The corridors behind the doors with the plates, and the rooms on their other side.
    private static let farSideFlag = 285, nearSideFlag = 286
    private static let limits = [128, 128, 128, 128, 128, 96, 96, 0]
    private static let lisaLimits = [128, 112, 128, 128, 0, 0, 0, 0]
    /// By room.
    static let rooms = [
        0, 0, 0, 0, 14, 2, 8, 8, 0, 0, 8, 6, 4, 1, 4, 4, 0, 0, 0, 0, 0, 2, 2, 4, 10, 2, 4, 2, 2, 10, 2, 4, 24, 40, 48,
        4, 4, 4, 2, 2, 2, 2, 2, 6, 16, 4, 16, 8, 2, 10, 14, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    ]

    func song(in scene: inout MusicScene) -> Int? { scene.has(237) ? Self.mainSong : Self.arrivalSong }

    func cue(in scene: inout MusicScene) -> MusicCue {
        switch scene.song {
        case Self.arrivalSong: return MusicCue(.allLayers, fadeSpeed: MusicCue.noFade, limits: Self.limits)
        case Self.returnSong:
            return MusicCue(returnLayers(in: scene), fadeSpeed: MusicCue.fade(0.15), limits: Self.limits)
        case Self.lisaSong where scene.room == 3: return lisaCue(in: scene)
        default: return MusicCue(layers(in: &scene), fadeSpeed: MusicCue.fade(0.15), limits: Self.limits)
        }
    }

    private func returnLayers(in scene: MusicScene) -> MusicFlags {
        guard scene.has(338) else { return .silence }
        guard !scene.has(340) else { return .layers(2) }

        return scene.has(339) ? .layers(1, 2, 3) : .layers(1)
    }

    private func layers(in scene: inout MusicScene) -> MusicFlags {
        let usual = MusicFlags(rawValue: Self.rooms[scene.room])
        switch scene.room {
        case 3: return [.silence, .ends]
        case 4:
            scene.flags.insert(Self.nearSideFlag)
            return scene.hasExaminationRoomKey ? usual : .silence
        case 5, 25, 37: return corridorLayers(in: &scene)
        case 23, 26, 38, 45:
            guard scene.has(Self.farSideFlag) else {
                return scene.has(Self.nearSideFlag) ? usual : .layers(1, 2, 3, 4)
            }

            scene.flags.insert(Self.nearSideFlag)
        case 6, 7, 10...15, 21, 22, 24, 27...32, 34...36, 39...44, 46, 47: scene.flags.insert(Self.nearSideFlag)
        case 58: return scene.has(260) ? usual : .silence
        default: break
        }
        return usual
    }

    private func corridorLayers(in scene: inout MusicScene) -> MusicFlags {
        if !scene.has(Self.farSideFlag) && scene.has(Self.nearSideFlag) {
            scene.flags.insert(Self.farSideFlag)
            scene.flags.remove(Self.nearSideFlag)
        }
        guard scene.has(Self.farSideFlag) else { return [.allLayers, .ignoresRadio] }

        return scene.has(Self.nearSideFlag)
            ? MusicFlags(rawValue: Self.rooms[scene.room]) : [.layers(1, 2, 3, 4, 5), .ignoresRadio]
    }

    private func lisaCue(in scene: MusicScene) -> MusicCue {
        let (flags, fadeSpeed): (MusicFlags, Int) =
            if !scene.has(293) {
                (.layers(2), MusicCue.noFade)
            } else if !scene.has(298) {
                (.layers(1), MusicCue.fade(0.25))
            } else if !scene.has(299) {
                (.layers(3), MusicCue.fade(0.125))
            } else if !scene.has(294) {
                ([.silence, .ends], MusicCue.fade(0.5))
            } else {
                (.silence, MusicCue.noFade)
            }
        return MusicCue(flags, fadeSpeed: fadeSpeed, limits: Self.lisaLimits)
    }
}
