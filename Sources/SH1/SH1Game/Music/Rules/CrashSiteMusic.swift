/// MAP0_S00, the way into the town.
struct CrashSiteMusic: MusicRule {
    /// The event flag that brings in each layer. The table is at 0x15d04 of the PAL overlay.
    ///
    /// Flag 3 follows the movie. Boxes on the way to the courtyard set flags 20...23, rows 34...37.
    /// The nightmare sets flag 24.
    static let layerFlags = [1: 3, 2: 20, 3: 22, 4: 23, 5: 21, 6: 24]
    static let firstBoxFlag = 20
    private static let lastBoxFlag = 23

    /// Without ``firstBoxFlag``, which Harry's death also clears, the last box silences the song.
    func cue(in scene: inout MusicScene) -> MusicCue {
        guard !scene.has(Self.lastBoxFlag) || scene.has(Self.firstBoxFlag) else {
            return MusicCue(.ignoresRadio, fadeSpeed: MusicCue.fade(0.3))
        }

        let layers = Self.layerFlags.filter { scene.has($0.value) }.keys
        let flags = layers.reduce(MusicFlags.ignoresRadio) { $0.union(.layers($1)) }
        return MusicCue(flags, fadeSpeed: MusicCue.fade(0.1))
    }
}
