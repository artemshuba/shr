/// The school after the fight, MAP1_S06.
struct BoilerRoomMusic: MusicRule {
    func cue(in scene: inout MusicScene) -> MusicCue {
        MusicCue(scene.has(133) ? .allLayers : .silence, fadeSpeed: MusicCue.fade(0.1))
    }
}
