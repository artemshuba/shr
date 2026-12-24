/// The school in the fog, MAP1_S00 and MAP1_S01.
struct SchoolMusic: MusicRule {
    private static let courtyard = 23
    /// By room.
    static let rooms = [
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 2, 0, 0, 0, 0, 0, 32, 2, 2, 2, 0, 0, 0, 0, 0, 4, 0, 0, 32, 4, 4, 2, 32,
        0, 0, 0, 2, 0, 0,
    ]

    func cue(in scene: inout MusicScene) -> MusicCue {
        var flags = MusicFlags(rawValue: Self.rooms[scene.room])
        if scene.room == Self.courtyard {
            flags = scene.has(71) && scene.has(72) ? [.allLayers, .ignoresRadio] : .layers(5)
        }
        return MusicCue(flags, fadeSpeed: MusicCue.fade(0.1))
    }
}
