/// Places that Harry passes once, MAP0_S02, MAP2_S01, MAP2_S04, MAP4_S01, MAP5_S02, MAP5_S03 and MAP6_S01.
struct RoomsMusic: MusicRule {
    /// D, M, C2, S2 and X.
    private static let boatSong = 7, lighthouseSong = 23, streetSong = 6, barSong = 29, lisaSong = 34, resortSong = 20
    private static let kaufmannHasVial = 391

    /// `g_BgmER_LayerLimits1` and those after it. Several of them are alike.
    private enum Limits {
        static let streets = [128, 128, 128, 0, 128, 0, 0, 0]
        static let shop = [128, 96, 96, 96, 0, 0, 0, 0]
        static let bar = [112, 96, 112, 128, 0, 0, 0, 0]
        static let quietBar = [96, 0, 0, 0, 0, 0, 0, 0]
        static let lighthouse = [112, 96, 112, 128, 128, 0, 0, 0]
    }

    /// MAP6_S01 follows the story and not the room.
    let isLighthouse: Bool

    func song(in scene: inout MusicScene) -> Int? {
        guard !isLighthouse else {
            let isEarly = !scene.has(424) || scene.has(425) && !scene.has(426)
            return isEarly ? Self.lighthouseSong : Self.resortSong
        }

        return switch scene.room {
        case 5: Self.streetSong
        case 17: Self.boatSong
        case 18: scene.has(379) ? Self.boatSong : Self.barSong
        default: nil
        }
    }

    func cue(in scene: inout MusicScene) -> MusicCue {
        switch scene.room {
        case 1:
            MusicCue(scene.has(182) ? .allLayers : [.silence, .ends], fadeSpeed: MusicCue.noFade)
        case 2...4:
            MusicCue(
                scene.allowsFlashlight ? .layers(1) : .silence, fadeSpeed: MusicCue.fade(0.1), limits: Limits.streets)
        case 5: MusicCue(.silence, fadeSpeed: MusicCue.fade(0.1))
        case 6...9: motelCue(in: scene)
        case 10, 12, 13: shopCue(in: scene)
        case 11: MusicCue([.silence, .ends], fadeSpeed: MusicCue.fade(0.1))
        case 17: MusicCue([.silence, .ends], fadeSpeed: MusicCue.fade(0.1), limits: Limits.bar)
        case 18: barCue(in: &scene)
        case 19, 20: lighthouseCue(in: scene)
        default: MusicCue(.allLayers, fadeSpeed: MusicCue.fade(0.1))
        }
    }

    private func motelCue(in scene: MusicScene) -> MusicCue {
        guard scene.song == Self.lisaSong else {
            return MusicCue(.silence, fadeSpeed: MusicCue.fade(0.1), limits: Limits.bar)
        }
        guard !scene.has(Self.kaufmannHasVial) else { return MusicCue([.silence, .ends], fadeSpeed: MusicCue.noFade) }

        return scene.has(395)
            ? MusicCue(.allLayers, fadeSpeed: MusicCue.noFade)
            : MusicCue([.silence, .ends], fadeSpeed: MusicCue.fade(0.1))
    }

    private func shopCue(in scene: MusicScene) -> MusicCue {
        let limits = Limits.shop
        if scene.has(312) { return MusicCue(.layers(2, 3), fadeSpeed: MusicCue.fade(0.25), limits: limits) }
        if scene.has(303) { return MusicCue(.layers(3), fadeSpeed: MusicCue.fade(0.25), limits: limits) }

        return scene.has(311)
            ? MusicCue(.layers(1), fadeSpeed: MusicCue.fade(0.125), limits: limits)
            : MusicCue([.silence, .ends], fadeSpeed: MusicCue.noFade, limits: limits)
    }

    private func barCue(in scene: inout MusicScene) -> MusicCue {
        let limits = scene.song == Self.boatSong ? Limits.bar : Limits.quietBar
        let silence: MusicFlags = [.silence, .ignoresRadio, .ends], playsFlag = 381
        let wasPlaying = scene.has(playsFlag)
        if scene.has(379) {
            scene.flags.remove(playsFlag)
            let fadeSpeed = wasPlaying ? MusicCue.noFade : MusicCue.fade(0.125)
            return MusicCue(silence, fadeSpeed: fadeSpeed, limits: limits)
        }

        return wasPlaying
            ? MusicCue([.allLayers, .ignoresRadio], fadeSpeed: MusicCue.noFade, limits: limits)
            : MusicCue(silence, fadeSpeed: MusicCue.fade(scene.has(378) ? 0.25 : 0.125), limits: limits)
    }

    private func lighthouseCue(in scene: MusicScene) -> MusicCue {
        let limits = Limits.lighthouse
        guard scene.song == Self.lighthouseSong else {
            return MusicCue(.layers(1, 2, 4), fadeSpeed: MusicCue.fade(0.1), limits: limits)
        }

        let flags: MusicFlags =
            if scene.has(423) && !scene.has(424) {
                scene.has(427) ? .layers(1, 3, 4) : .layers(1, 2, 3)
            } else {
                scene.has(425) && !scene.has(426) ? .layers(1, 2) : .layers(1)
            }
        return MusicCue(flags, fadeSpeed: MusicCue.fade(0.25), limits: limits)
    }
}
