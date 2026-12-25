import SHCore

/// The amusement park, MAP6_S04 and MAP6_S05.
struct AmusementParkMusic: MusicRule {
    /// Z, Z3 and Z2.
    private static let cybilSong = 36, parkSong = 37
    static let carouselSong = 39
    /// The event flags of the merry-go-round: Harry is there, and Cybil has come at him.
    static let carouselOpen = 440, cybilAwake = 443
    /// Q12 on the axes of the disc.
    private static let entrance = SIMD3(MusicCue.fade(-16), 0, MusicCue.fade(-64)), entranceRadius = MusicCue.fade(10)
    private static let cybilLimits = [128, 128, 0, 0, 128, 128, 0, 0]

    private var carouselLimits = [128, 128, 128, 128, 128, 0, 0, 0]
    private var parkLimits = [128, 128, 128, 0, 0, 0, 0, 0]

    func song(in scene: inout MusicScene) -> Int? { scene.has(Self.carouselOpen) ? Self.carouselSong : Self.parkSong }

    mutating func cue(in scene: inout MusicScene) -> MusicCue {
        switch scene.song {
        case Self.cybilSong: cybilCue(in: scene)
        case Self.carouselSong: carouselCue(in: scene)
        default: parkCue(in: scene)
        }
    }

    private func cybilCue(in scene: MusicScene) -> MusicCue {
        let limits = Self.cybilLimits
        guard !scene.has(465) else { return MusicCue(.layers(5), fadeSpeed: MusicCue.fade(0.1), limits: limits) }

        return scene.has(464)
            ? MusicCue(.layers(4), fadeSpeed: MusicCue.fade(0.1), limits: limits)
            : MusicCue(.layers(1), fadeSpeed: MusicCue.noFade, limits: limits)
    }

    private mutating func carouselCue(in scene: MusicScene) -> MusicCue {
        let (flags, fadeSpeed) = scene.has(445) ? fightLayers(in: scene) : approachLayers(in: scene)
        return MusicCue(flags.union(.ignoresRadio), fadeSpeed: fadeSpeed, limits: carouselLimits)
    }

    private mutating func approachLayers(in scene: MusicScene) -> (MusicFlags, Int) {
        carouselLimits[1] = 96
        guard scene.has(Self.cybilAwake) else {
            return (scene.has(461) ? .layers(2) : [.silence, .ends], MusicCue.noFade)
        }

        return (scene.has(444) || scene.has(455) ? .layers(1, 3) : .layers(3), MusicCue.fade(0.2))
    }

    private mutating func fightLayers(in scene: MusicScene) -> (MusicFlags, Int) {
        guard !scene.has(448) else { return (scene.has(462) ? .layers(4) : [], MusicCue.fade(0.2)) }

        if scene.has(470) {
            carouselLimits[1] = 128
            guard !scene.has(447) else { return (.silence, MusicCue.noFade) }

            return (scene.has(463) ? .silence : .layers(1), MusicCue.fade(0.5))
        }

        carouselLimits[1] = scene.has(446) ? 0 : 96
        return scene.has(446) ? (.silence, MusicCue.noFade) : (.layers(1, 3), MusicCue.fade(0.2))
    }

    /// The carousel is heard from its room only, and less the farther Harry is from the entrance.
    private mutating func parkCue(in scene: MusicScene) -> MusicCue {
        var flags = MusicFlags.silence, volume = 0
        switch scene.room {
        case 1, 2, 4, 5: flags = .layers(1)
        case 3:
            flags = .layers(2)
            let distance = max(0, scene.position.distance(to: Self.entrance) - Self.entranceRadius)
            volume = max(0, 128 - (distance * 16) >> 12)
        default: break
        }
        parkLimits[2] = volume
        return MusicCue(flags, fadeSpeed: MusicCue.fade(0.2), limits: parkLimits)
    }
}
