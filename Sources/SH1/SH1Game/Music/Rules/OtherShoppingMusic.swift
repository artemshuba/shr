/// The shops of the other world and their two monsters, MAP4_S02, MAP4_S03 and MAP4_S05.
struct OtherShoppingMusic: MusicRule {
    /// G and W2.
    private static let mothSong = 13, wormSong = 33
    /// Harry has seen the first street.
    private static let streetFlag = 314, streetEnd = MusicCue.fade(40)
    /// Harry has left the hall with the escalators.
    private static let hallLeft = 334
    /// Q12 with Y down: the ground and the roof of the last fight.
    private static let ground = MusicCue.fade(-0.5), roof = MusicCue.fade(-2.5)
    private static let limits = [128, 128, 96, 80, 80, 112, 0, 0]
    /// The hall of the worm, and the flag that it is there. The second flag comes with a skipped scene.
    static let wormHall = 20, wormAwake = 324
    private static let wormSkipped = 329
    /// The roof, and the flag that the moth is there.
    static let mothRoof = 14, mothAwake = 348
    /// By room.
    static let rooms = [0, 48, 40, 40, 60, 36, 56, 52, 0, 44, 0, 44, 52, 32, 32, 6, 0, 2, 0, 0, 0, 0]

    /// `sharedData_800ED420_4_s02`. It keeps the last side while Harry is between the ground and the roof.
    private var mothLayers: MusicFlags = [.layers(1, 3), .ignoresRadio]

    mutating func cue(in scene: inout MusicScene) -> MusicCue {
        switch scene.song {
        case Self.mothSong: mothCue(in: scene)
        case Self.wormSong: wormCue(in: &scene)
        default: MusicCue(streetLayers(in: &scene), fadeSpeed: MusicCue.fade(0.1), limits: Self.limits)
        }
    }

    private func streetLayers(in scene: inout MusicScene) -> MusicFlags {
        guard !scene.has(Self.streetFlag) else { return MusicFlags(rawValue: Self.rooms[scene.room]) }

        if scene.position.z < Self.streetEnd { scene.flags.insert(Self.streetFlag) }
        return .layers(1)
    }

    // MARK: - The moth

    private mutating func mothCue(in scene: MusicScene) -> MusicCue {
        switch scene.room {
        case Self.mothRoof: mothFightCue(in: scene)
        case 15: MusicCue(.layers(2), fadeSpeed: MusicCue.fade(0.1))
        case 16: MusicCue(.layers(1, 2), fadeSpeed: MusicCue.fade(0.1))
        default: MusicCue(.silence, fadeSpeed: MusicCue.fade(0.1))
        }
    }

    private mutating func mothFightCue(in scene: MusicScene) -> MusicCue {
        let silence: MusicFlags = [.silence, .ignoresRadio]
        if scene.has(352) { return MusicCue(silence, fadeSpeed: MusicCue.fade(10)) }
        if scene.has(350) { return MusicCue(silence, fadeSpeed: MusicCue.fade(0.125)) }
        guard scene.has(Self.mothAwake) else { return MusicCue(silence, fadeSpeed: MusicCue.fade(1)) }

        let health = scene.boss.health
        guard health >= MusicCue.fade(1000) else {
            return MusicCue([.allLayers, .ignoresRadio], fadeSpeed: MusicCue.fade(0.1))
        }

        if scene.position.y > Self.ground {
            mothLayers = [.layers(1, 3), .ignoresRadio]
        } else if scene.position.y < Self.roof {
            mothLayers = [.layers(1, 4), .ignoresRadio]
        }
        var flags = mothLayers
        if health < MusicCue.fade(3000) { flags.insert(.layers(2)) }
        if health < MusicCue.fade(2000) { flags.insert(.layers(5)) }
        return MusicCue(flags, fadeSpeed: MusicCue.fade(0.1))
    }

    // MARK: - The worm

    private func wormCue(in scene: inout MusicScene) -> MusicCue {
        switch scene.room {
        case 18:
            guard !scene.has(Self.hallLeft) && scene.has(333) else {
                return MusicCue(.layers(1), fadeSpeed: MusicCue.fade(0.1))
            }

            return scene.has(330)
                ? MusicCue(.layers(1, 2, 3, 4), fadeSpeed: MusicCue.fade(40))
                : MusicCue(.layers(1, 2, 3), fadeSpeed: MusicCue.fade(0.1))
        case 19:
            scene.flags.insert(Self.hallLeft)
            let flags: MusicFlags = scene.has(320) ? .silence : .layers(2)
            return MusicCue(flags.union(.ignoresRadio), fadeSpeed: MusicCue.fade(0.1))
        case Self.wormHall: return wormFightCue(in: scene)
        case 21: return MusicCue(.layers(3), fadeSpeed: MusicCue.fade(0.1))
        default: return MusicCue([.silence, .ignoresRadio], fadeSpeed: MusicCue.fade(0.1))
        }
    }

    private func wormFightCue(in scene: MusicScene) -> MusicCue {
        guard !scene.has(327) && (scene.has(Self.wormAwake) || scene.has(Self.wormSkipped)) else {
            return MusicCue([.layers(4), .ignoresRadio], fadeSpeed: MusicCue.fade(0.1))
        }

        // The worm is out of the ground.
        let isNear = scene.boss.health > 0 && scene.boss.height < MusicCue.fade(1)
        return MusicCue([isNear ? .layers(5, 6) : .layers(5), .ignoresRadio], fadeSpeed: MusicCue.fade(0.5))
    }
}
