/// The song that two late parts of the game keep for their menus.
enum MenuMusic {
    /// C.
    static let song = 5

    static func cue(in scene: MusicScene, limits: [Int] = MusicCue.fullLimits) -> MusicCue {
        let plays =
            switch scene.screen {
            case .game: false
            case .inventory(let isClosing): !isClosing && !scene.comesFromSaving
            case .status: !scene.comesFromSaving
            case .save(let isFadingOut): !isFadingOut
            }
        var cue = MusicCue(
            plays ? .allLayers : [.silence, .ends], fadeSpeed: plays ? MusicCue.noFade : MusicCue.fade(3),
            limits: limits)
        cue.ignoresMenus = true
        return cue
    }
}
