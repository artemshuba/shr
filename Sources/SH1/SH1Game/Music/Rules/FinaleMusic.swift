/// The two last fights in MAP7_S03.
enum FinaleMusic {
    /// Y and Z4.
    static let incubatorSong = 35, incubusSong = 40
    /// Kaufmann throws the Aglaophotis at the Incubator, and the Incubus comes out.
    static let kaufmannHasVial = 391
    /// Set as the scene before a fight ends.
    static let fightBegun = 577
    private static let incubusLimits = [128, 128, 128, 128, 128, 128, 64, 64]
    /// Q12.
    private static let fullVolume = 4096
    private static let end: MusicFlags = [.silence, .ignoresRadio, .ends]

    static func song(in scene: MusicScene) -> Int { scene.has(kaufmannHasVial) ? incubusSong : incubatorSong }

    static func incubatorCue(in scene: MusicScene) -> MusicCue {
        if scene.has(582) { return MusicCue(end, fadeSpeed: MusicCue.fade(0.1)) }
        if scene.has(580) {
            return scene.has(575)
                ? MusicCue(end, fadeSpeed: MusicCue.fade(0.5))
                : MusicCue([.layers(5), .ignoresRadio], fadeSpeed: MusicCue.noFade)
        }
        if scene.has(fightBegun) {
            let isWeak = scene.boss.health < MusicCue.fade(500)
            let flags: MusicFlags = isWeak ? .layers(1, 2, 3, 4, 5) : .layers(3, 5)
            return MusicCue(flags.union(.ignoresRadio), fadeSpeed: MusicCue.fade(0.1))
        }

        let layerFlags = [591, 592, 593, 575]
        var flags = MusicFlags.ignoresRadio
        for (index, flag) in layerFlags.enumerated() where scene.has(flag) { flags.insert(.layers(index + 1)) }
        return MusicCue(
            flags == .ignoresRadio ? end : flags, fadeSpeed: scene.has(576) ? MusicCue.noFade : MusicCue.fade(0.1))
    }

    static func incubusCue(in scene: MusicScene) -> MusicCue {
        let silence: MusicFlags = [.silence, .ignoresRadio]
        if scene.has(575) { return cue(silence, MusicCue.fade(0.25)) }
        if scene.has(580) { return cue(end, MusicCue.fade(2)) }
        if scene.has(578) {
            guard scene.has(593) else { return cue(silence, MusicCue.noFade) }

            return cue([scene.has(592) ? .layers(5, 6, 7) : .layers(5), .ignoresRadio], MusicCue.fade(0.1))
        }
        guard scene.has(fightBegun) || scene.has(591) else { return cue(end, MusicCue.fade(0.1)) }

        return scene.volumes[1] == fullVolume ? fightCue(in: scene) : openingCue(in: scene)
    }

    /// The first layer comes in on its own, at once.
    private static func openingCue(in scene: MusicScene) -> MusicCue {
        var cue = cue(
            [.layers(1), .ignoresRadio], scene.has(fightBegun) ? MusicCue.noFade : MusicCue.fade(0.1))
        cue.startsAtOnce = scene.volumes[0] != fullVolume
        return cue
    }

    private static func fightCue(in scene: MusicScene) -> MusicCue {
        guard !scene.has(fightBegun) else {
            return cue(
                [scene.boss.isHit ? .layers(1, 2, 3, 4) : .layers(1), .ignoresRadio], MusicCue.fade(1))
        }

        // Each layer waits for the one before it.
        let flags: MusicFlags =
            if scene.volumes[2] == fullVolume {
                scene.volumes[3] == fullVolume ? .layers(1, 2, 3, 4) : .layers(1, 2, 3)
            } else {
                scene.has(576) ? .layers(1, 2) : .layers(1)
            }
        return cue(flags.union(.ignoresRadio), MusicCue.fade(0.12))
    }

    private static func cue(_ flags: MusicFlags, _ fadeSpeed: Int) -> MusicCue {
        MusicCue(flags, fadeSpeed: fadeSpeed, limits: incubusLimits)
    }
}
