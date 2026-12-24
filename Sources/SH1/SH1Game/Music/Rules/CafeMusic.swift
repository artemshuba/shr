/// MAP0_S01, the café.
struct CafeMusic: MusicRule {
    /// E, T2 and C2.
    static let talkSong = 9, fightSong = 30, streetSong = 6
    /// Harry has left for the town.
    private static let leftFlag = 146

    func song(in scene: inout MusicScene) -> Int? {
        guard !scene.has(CafeFlag.birdDied) else { return Self.streetSong }

        return scene.has(CafeFlag.talkEnded) ? Self.fightSong : Self.talkSong
    }

    func cue(in scene: inout MusicScene) -> MusicCue {
        let isBirdDead = scene.has(CafeFlag.birdDied)
        guard !scene.has(Self.leftFlag) else { return MusicCue(.silence, fadeSpeed: MusicCue.fade(0.333)) }

        if !isBirdDead && !scene.has(CafeFlag.talkEnded) {
            let plays = scene.has(CafeFlag.moviePlayed) && scene.song == Self.talkSong
            return MusicCue(plays ? .layers(1) : [.silence, .ends], fadeSpeed: MusicCue.noFade)
        }
        guard scene.has(CafeFlag.fightBegan) else { return MusicCue(.silence, fadeSpeed: MusicCue.fade(0.333)) }

        return isBirdDead
            ? MusicCue([.silence, .ends], fadeSpeed: MusicCue.fade(0.125))
            : MusicCue(.ignoresRadio, fadeSpeed: MusicCue.noFade)
    }
}
