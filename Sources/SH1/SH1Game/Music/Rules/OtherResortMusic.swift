/// The resort area of the other world, MAP6_S00 and MAP6_S02.
struct OtherResortMusic: MusicRule {
    /// L and UFO.
    private static let motelSong = 21, saucerSong = 41
    private static let waveLayer = 2
    /// Rooms where the wave is stronger, and its strength of 128 there and elsewhere.
    private static let loudRooms = 15...19, loud = 127, usual = 96
    /// By room, before and after flag 410.
    static let rooms = [0, 0, 0, 38, 0, 0, 0, 0, 0, 0, 0, 0, 0, 6, 70, 14, 22, 30, 62, 126, 0, 0]
    static let laterRooms = [0, 0, 0, 38, 0, 0, 0, 0, 0, 0, 0, 0, 0, 6, 70, 14, 22, 22, 14, 14, 0, 0]

    private var wave = MusicWave()
    private var limits = [128, 128, 128, 128, 128, 48, 40, 56]

    mutating func cue(in scene: inout MusicScene) -> MusicCue {
        let strength = Self.loudRooms.contains(scene.room) ? Self.loud : Self.usual
        limits[Self.waveLayer] = (strength * (wave.next(elapsed: scene.elapsed, base: MusicCue.fade(3)) / 4)) >> 12

        switch scene.song {
        case MenuMusic.song: return MenuMusic.cue(in: scene, limits: limits)
        case Self.saucerSong: return saucerCue(in: scene)
        case Self.motelSong: return MusicCue(motelLayers(in: scene), fadeSpeed: MusicCue.fade(0.2), limits: limits)
        default: return MusicCue(layers(in: scene), fadeSpeed: MusicCue.fade(0.2), limits: limits)
        }
    }

    private func layers(in scene: MusicScene) -> MusicFlags {
        if scene.has(410) {
            let flags = MusicFlags(rawValue: Self.laterRooms[scene.room])
            return scene.has(426) ? flags.union(.layers(7)) : flags
        }

        return scene.has(402) ? MusicFlags(rawValue: Self.rooms[scene.room]) : .layers(1, 2)
    }

    private func motelLayers(in scene: MusicScene) -> MusicFlags {
        guard !scene.has(469) else { return [.silence, .ignoresRadio, .ends] }

        return scene.has(417) && !scene.has(460) ? [.silence, .ignoresRadio] : [.allLayers, .ignoresRadio]
    }

    private func saucerCue(in scene: MusicScene) -> MusicCue {
        if scene.has(419) { return MusicCue([.layers(2), .ignoresRadio], fadeSpeed: MusicCue.fade(2)) }

        return scene.has(418)
            ? MusicCue([.silence, .ignoresRadio, .ends], fadeSpeed: MusicCue.fade(0.2))
            : MusicCue([.layers(1), .ignoresRadio], fadeSpeed: MusicCue.fade(2))
    }
}
