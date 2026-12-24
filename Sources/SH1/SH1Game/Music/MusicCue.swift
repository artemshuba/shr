/// What a map asks of its music at one update: the layers to hear and how fast to reach them.
struct MusicCue: Sendable, Equatable {
    /// `g_Bgm_ChannelLimits`
    static let fullLimits = [Int](repeating: 128, count: 8)

    /// Layers 1...7. The rest fade out.
    let layers: Set<Int>
    /// Q12 volume a second for a fade out. A fade in takes half the time.
    let fadeSpeed: Int
    /// Whether the song as a whole is heard. Without it every layer goes silent.
    var hasSong = true
    /// `BgmFlag_MuteAll`: the song ends once it cannot be heard any more.
    var endsSong = false
    /// The noise of the radio leaves the song as loud as it is.
    var ignoresRadio = false
    /// The song stays as loud in the menus.
    var ignoresMenus = false
    /// The song is as quiet as under the noise of the radio.
    var isLowered = false
    /// The first layer is on at once instead of coming in over silence.
    var startsAtOnce = false
    /// How much of each volume is left, of 128. Entry 0 belongs to the song as a whole.
    var limits = fullLimits
}

extension MusicCue {
    /// Q12(240), which leaves no fade.
    static let noFade = 240 * 4096
    private static let layerNumbers = 1...7

    /// The arguments of `Bgm_LayersUpdate`.
    init(_ flags: MusicFlags, fadeSpeed: Int, limits: [Int] = fullLimits) {
        let isSilent = flags.contains(.silence)
        layers = isSilent ? [] : Set(Self.layerNumbers.filter { flags.contains(.layers($0)) })
        self.fadeSpeed = fadeSpeed
        hasSong = !isSilent
        endsSong = flags.contains(.ends)
        ignoresRadio = flags.contains(.ignoresRadio)
        self.limits = limits
    }

    /// What `Bgm_LayersUpdate` makes of the cue once Harry is dead. Only the radio and menus still count.
    var afterDeath: MusicCue {
        var cue = MusicCue(
            ignoresRadio ? [.silence, .ignoresRadio] : .silence, fadeSpeed: Self.fade(0.2), limits: limits)
        cue.ignoresMenus = ignoresMenus
        cue.isLowered = isLowered
        cue.startsAtOnce = startsAtOnce
        return cue
    }

    /// `BgmStatusFlag_RequestMute`, with which `Bgm_CrossfadeToTrack` holds the music back for another song.
    var ending: MusicCue { MusicCue([.silence, .ends], fadeSpeed: fadeSpeed, limits: limits) }

    /// Q12, rounded down.
    static func fade(_ volume: Double) -> Int { Int(volume * 4096) }
}
