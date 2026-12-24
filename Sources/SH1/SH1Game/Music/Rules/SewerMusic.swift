/// The sewers, MAP5_S00.
struct SewerMusic: MusicRule {
    private static let limits = [128, 128, 255, 128, 128, 128, 0, 0]
    /// By room.
    static let rooms = [0, 6, 2, 12, 6, 36, 6, 12, 32, 2, 6, 8, 20, 12, 36, 0, 0, 0, 0, 0, 0, 0]

    func cue(in scene: inout MusicScene) -> MusicCue {
        var flags = MusicFlags(rawValue: Self.rooms[scene.room])
        if scene.has(354) { flags.insert(.layers(1, 3, 5)) }
        return MusicCue(flags, fadeSpeed: MusicCue.fade(0.25), limits: Self.limits)
    }
}
