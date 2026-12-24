import SH1Assets

/// The music of a story map on the simulation clock.
///
/// `Bgm_Update` runs once for each frame of the original. SHR updates the layers at the
/// nominal 25 PAL frames a second. The world skips ``tick(flags:isDead:)`` whenever the original
/// stops its frames, during the movie and while a room loads. The volumes hold then and the
/// song plays on.
struct StoryMusic: Sendable {
    private static let frameRate = 25
    private static let ticksPerSecond = 120

    private let location: Location
    /// The place of the current song among those of the map.
    private var song: Int
    /// The song that waits for the current one to end.
    private var nextSong: Int?
    private var layers = MusicLayers()
    private var frames = EventClock(hz: frameRate)
    /// Starts full, so that the first tick is a frame.
    private var phase = ticksPerSecond - frameRate

    var mix: MusicMix? {
        var mix = layers.mix
        mix?.song = song
        return mix
    }
    /// `Bgm_CrossfadeToTrack` is still at work.
    var isChanging: Bool { nextSong != nil }

    init(_ location: Location = .opening, song: Int = 0) {
        self.location = location
        self.song = song
    }

    /// `SD_Call(23)`.
    mutating func fadeOut() { layers.fadeOut() }

    /// `Bgm_CrossfadeToTrack`. Nothing happens if the song is already on.
    mutating func change(to song: Int) {
        guard song != self.song else { return }

        nextSong = song
        layers.fadeOut()
    }

    /// Counts one simulation tick. `flags` are the event flags that are set.
    /// - Parameter isDead: Whether Harry has just lost his last health.
    mutating func tick(flags: Set<Int>, isDead: Bool = false) {
        phase += Self.frameRate
        guard phase >= Self.ticksPerSecond else { return }

        phase -= Self.ticksPerSecond
        layers.update(cue(flags: flags, isDead: isDead), raw: frames.tick())
        if let next = nextSong, !layers.isSounding {
            song = next
            nextSong = nil
        }
    }

    private func cue(flags: Set<Int>, isDead: Bool) -> MusicCue {
        guard nextSong == nil else { return .change }

        return location == .cafe
            ? .cafe(flags: flags, song: song, isDead: isDead) : .crashSite(flags: flags, isDead: isDead)
    }
}
