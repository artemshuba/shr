/// Nowhere, MAP7_S00 to MAP7_S02, and the last fights in MAP7_S03.
struct NowhereMusic: MusicRule {
    /// B2, E2, H2, G2, M and T.
    private static let doorSong = 4, wardSong = 10, stairsSong = 15, mainSong = 14, lateSong = 22, birthSong = 29
    /// The story has changed the song, and its first request is over.
    private static let lateFlag = 481, askedFlag = 574
    /// Voices of the children in the last room, in their order.
    private static let childFlags = 540...544

    private enum Limits {
        static let door = [112, 128, 128, 0, 0, 0, 0, 0]
        static let ward = [128, 0, 0, 0, 0, 0, 0, 0]
        static let main = [128, 128, 128, 128, 128, 128, 0, 0]
        static let birth = [128, 0, 0, 0, 0, 0, 0, 0]
    }

    /// By room.
    static let rooms = [
        0, 0, 0, 0, 2, 4, 2, 4, 2, 2, 16, 2, 4, 4, 4, 2, 2, 2, 4, 8, 4, 513, 8, 2, 4, 8, 4, 2, 4, 8, 1, 4, 8, 1, 1, 1,
        1, 0,
    ]

    let isFinale: Bool

    func song(in scene: inout MusicScene) -> Int? {
        guard !isFinale else { return FinaleMusic.song(in: scene) }
        guard scene.room != 3 else { return Self.stairsSong }
        guard scene.has(Self.lateFlag) else { return Self.mainSong }
        guard scene.has(Self.askedFlag) else {
            scene.flags.insert(Self.askedFlag)
            return nil
        }

        return Self.lateSong
    }

    func cue(in scene: inout MusicScene) -> MusicCue {
        switch scene.song {
        case MenuMusic.song: MenuMusic.cue(in: scene)
        case Self.doorSong: doorCue(in: &scene)
        case Self.wardSong, Self.stairsSong: wardCue(in: scene)
        case Self.mainSong, Self.lateSong: mainCue(in: scene)
        case Self.birthSong: birthCue(in: scene)
        case FinaleMusic.incubatorSong: FinaleMusic.incubatorCue(in: scene)
        case FinaleMusic.incubusSong: FinaleMusic.incubusCue(in: scene)
        default: MusicCue(.silence, fadeSpeed: MusicCue.fade(0.1))
        }
    }

    // MARK: - Songs of a single place

    private func doorCue(in scene: inout MusicScene) -> MusicCue {
        let end: MusicFlags = [.silence, .ends], endedFlag = 572
        let isRequested = scene.has(571), hasEnded = scene.has(endedFlag)
        func cue(_ flags: MusicFlags, _ fadeSpeed: Int) -> MusicCue {
            MusicCue(flags, fadeSpeed: fadeSpeed, limits: Limits.door)
        }

        guard [20, 21, 23, 24].contains(scene.room) else { return cue(end, MusicCue.fade(0.1)) }
        if scene.has(482) || scene.has(483) { return cue(.layers(2), MusicCue.noFade) }
        if isRequested && hasEnded { return cue(.layers(2), MusicCue.fade(5)) }
        if hasEnded { return cue(end, MusicCue.fade(1)) }
        guard isRequested || scene.has(570) else { return cue(.layers(1), MusicCue.fade(0.1)) }

        if !scene.isSounding { scene.flags.insert(endedFlag) }
        return cue(end, isRequested ? MusicCue.noFade : MusicCue.fade(1))
    }

    private func wardCue(in scene: MusicScene) -> MusicCue {
        let (flags, fadeSpeed): (MusicFlags, Int) =
            switch scene.room {
            case 1 where !scene.has(476): (.silence, MusicCue.fade(0.1))
            case 1 where scene.has(471): ([.silence, .ends], MusicCue.noFade)
            case 1: scene.has(474) ? (.silence, MusicCue.fade(0.1)) : (.allLayers, MusicCue.noFade)
            case 2: scene.has(475) ? (.allLayers, MusicCue.fade(1)) : ([.silence, .ends], MusicCue.fade(0.25))
            case 3: ([.silence, .ends], MusicCue.fade(0.15))
            default: (.silence, MusicCue.fade(0.1))
            }
        return MusicCue(flags, fadeSpeed: fadeSpeed, limits: Limits.ward)
    }

    private func birthCue(in scene: MusicScene) -> MusicCue {
        let hasBegun = scene.has(576)
        var cue = MusicCue(
            hasBegun ? .ignoresRadio : [.silence, .ignoresRadio], fadeSpeed: MusicCue.noFade, limits: Limits.birth)
        cue.isLowered = hasBegun && scene.has(591)
        return cue
    }

    // MARK: - The song of most rooms

    private func mainCue(in scene: MusicScene) -> MusicCue {
        let isLate = scene.song == Self.lateSong
        var flags = mainLayers(in: scene, isLate: isLate)
        if isLate { flags = Self.swapped(flags) }
        let fadeSpeed =
            switch scene.room {
            case 21: MusicCue.noFade
            case 32 where !scene.has(551): MusicCue.noFade
            case 36: MusicCue.fade(0.5)
            default: MusicCue.fade(0.1)
            }
        return MusicCue(flags, fadeSpeed: fadeSpeed, limits: Limits.main)
    }

    private func mainLayers(in scene: MusicScene, isLate: Bool) -> MusicFlags {
        var flags = MusicFlags(rawValue: Self.rooms[scene.room])
        switch scene.room {
        case 4 where !scene.has(485), 7 where !scene.has(527), 31 where !scene.has(548), 32 where !scene.has(551):
            return .silence
        case 17 where scene.has(486): return scene.has(549) ? .layers(2) : .layers(4)
        case 22 where scene.has(487) && !scene.has(489): return .layers(2, 3)
        case 25:
            if !scene.has(492) && scene.has(498) { flags.insert(.layers(2)) }
            if !scene.has(494) && scene.has(499) { flags.insert(.layers(1)) }
        case 29: return hallLayers(in: scene, isLate: isLate)
        case 33 where !scene.has(560):
            // Every voice moves the others up by one layer.
            let voices = Self.childFlags.filter(scene.has).count
            return MusicFlags(
                rawValue: (0..<voices).reduce(0) { flags, _ in flags * 2 | MusicFlags.layers(1).rawValue })
        default: break
        }
        return flags
    }

    private func hallLayers(in scene: MusicScene, isLate: Bool) -> MusicFlags {
        if scene.has(555) { return isLate ? .layers(2) : .layers(3) }
        if scene.has(573) {
            let flags: MusicFlags = isLate ? .layers(3) : .layers(1)
            return scene.has(552) ? flags : flags.union(.layers(4))
        }
        guard !scene.has(557) else { return .layers(4) }

        return scene.has(538) ? .layers(2, 3) : .layers(2)
    }

    /// M has the first two layers of G2 the other way round.
    private static func swapped(_ flags: MusicFlags) -> MusicFlags {
        var result = flags.subtracting(.layers(1, 2))
        if flags.contains(.layers(1)) { result.insert(.layers(2)) }
        if flags.contains(.layers(2)) { result.insert(.layers(1)) }
        return result
    }
}
