/// The streets of the old and the central town, MAP2_S00 and MAP2_S03.
struct TownMusic: MusicRule {
    private static let limits = [128, 128, 128, 0, 128, 0, 0, 0]

    func cue(in scene: inout MusicScene) -> MusicCue {
        let isDark = scene.allowsFlashlight
        var flags: MusicFlags = isDark ? .layers(2) : .layers(1)
        switch scene.room {
        case 27, 30: flags.insert(.layers(1))
        case 33: if !scene.has(195) && scene.has(165) { flags.insert(.layers(4)) }
        case 35: flags = .layers(1, 2)
        case 37, 38: flags = isDark ? .layers(1) : .silence
        default: break
        }
        return MusicCue(flags, fadeSpeed: MusicCue.fade(0.1), limits: Self.limits)
    }
}
