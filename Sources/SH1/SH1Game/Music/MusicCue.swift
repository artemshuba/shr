/// What a map asks of its music at one update: the layers to hear and how fast to reach them.
struct MusicCue: Sendable, Equatable {
    /// Layers 1...7. The rest fade out.
    let layers: Set<Int>
    /// Q12 volume a second for a fade out. A fade in takes half the time.
    let fadeSpeed: Int
    /// Whether the song as a whole is heard. Without it every layer goes silent.
    var hasSong = true
    /// `BgmFlag_MuteAll`: the song ends once it cannot be heard any more.
    var endsSong = false
}

extension MusicCue {
    /// The event flag that brings in each layer of MAP0_S00. The table is at 0x15d04 of the PAL overlay.
    ///
    /// Flag 3 follows the movie. Boxes on the way to the courtyard set flags 20...23, rows 34...37.
    /// The nightmare sets flag 24.
    static let crashSiteFlags = [1: 3, 2: 20, 3: 22, 4: 23, 5: 21, 6: 24]
    static let firstBoxFlag = 20
    private static let lastBoxFlag = 23
    /// Q12(0.1), Q12(0.3), Q12(0.333) and Q12(0.125).
    private static let slowFade = 409, quickFade = 1228, usualFade = 1364, longFade = 512
    /// Q12(0.2), whatever the map asks for.
    private static let deathFade = 819
    /// Q12(240), which leaves no fade.
    private static let noFade = 240 * 4096

    /// `Bgm_CrossfadeToTrack` holds the music back until another song can start.
    static let change = MusicCue(layers: [], fadeSpeed: usualFade, hasSong: false, endsSong: true)

    /// `Map_RoomBgmInit` of MAP0_S00. Without ``firstBoxFlag``, which Harry's death also clears, the last box
    /// silences the song.
    static func crashSite(flags: Set<Int>, isDead: Bool = false) -> MusicCue {
        guard !isDead, !flags.contains(lastBoxFlag) || flags.contains(firstBoxFlag) else {
            return MusicCue(layers: [], fadeSpeed: quickFade)
        }

        let layers = crashSiteFlags.filter { flags.contains($0.value) }.keys
        return MusicCue(layers: Set(layers), fadeSpeed: slowFade)
    }

    /// `Map_BgmLayersUpdate` of MAP0_S01.
    static func cafe(flags: Set<Int>, song: Int, isDead: Bool = false) -> MusicCue {
        guard !isDead else { return MusicCue(layers: [], fadeSpeed: deathFade, hasSong: false) }

        let isBirdDead = flags.contains(CafeFlag.birdDied)
        if !isBirdDead && !flags.contains(CafeFlag.talkEnded) {
            let plays = flags.contains(CafeFlag.moviePlayed) && song == 0
            return MusicCue(layers: plays ? [2] : [], fadeSpeed: noFade, hasSong: plays, endsSong: !plays)
        }

        guard flags.contains(CafeFlag.fightBegan) else {
            return MusicCue(layers: [], fadeSpeed: usualFade, hasSong: false)
        }

        return isBirdDead
            ? MusicCue(layers: [], fadeSpeed: longFade, hasSong: false, endsSong: true)
            : MusicCue(layers: [], fadeSpeed: noFade)
    }
}
