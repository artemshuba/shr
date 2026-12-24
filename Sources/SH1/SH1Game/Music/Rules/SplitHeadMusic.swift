/// The fight with the Split Head, MAP1_S05.
struct SplitHeadMusic: MusicRule {
    func cue(in scene: inout MusicScene) -> MusicCue {
        let flags: MusicFlags = scene.boss.health <= 0 ? .silence : scene.boss.isOpen ? .layers(1, 2) : .layers(1)
        return MusicCue(flags, fadeSpeed: MusicCue.fade(0.1))
    }
}
