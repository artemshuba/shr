import SH1Assets

/// The music of a story map on the simulation clock.
///
/// `Bgm_Update` runs once for each frame of the original. SHR updates the layers at the
/// nominal 25 PAL frames a second. The world skips ``tick(_:)`` whenever the original
/// stops its frames, during the movie and while a room loads. The volumes hold then and the
/// song plays on.
struct StoryMusic: Sendable {
    private static let frameRate = 25
    private static let ticksPerSecond = 120

    /// The numbers of the songs that the map can ask for.
    private let songs: [Int]
    private var rule: any MusicRule
    /// The number of the current one.
    private(set) var song: Int
    /// The song that waits for the current one to end.
    private var nextSong: Int?
    private var layers = MusicLayers()
    private var frames = EventClock(hz: frameRate)
    /// Starts full, so that the first tick is a frame.
    private var phase = ticksPerSecond - frameRate

    var mix: MusicMix? {
        var mix = layers.mix
        mix?.song = songs.firstIndex(of: song) ?? 0
        return mix
    }
    /// `Bgm_CrossfadeToTrack` is still at work.
    var isChanging: Bool { nextSong != nil }

    /// - Parameters:
    ///   - songs: At least one.
    ///   - first: The song that the map starts with. Nil for the first of ``songs``.
    init(_ map: MapName, songs: [Int], first: Int? = nil) {
        self.songs = songs
        rule = MapRules.rule(for: map)
        song = first.flatMap { songs.contains($0) ? $0 : nil } ?? songs[0]
    }

    /// `Sd_MidiChannelTaskGet`
    var isFadingOut: Bool { layers.isFadingOut }

    /// `SD_Call(23)`.
    mutating func fadeOut() { layers.fadeOut() }

    /// `Bgm_CrossfadeToTrack`. Nothing happens if the song is already on.
    mutating func change(to song: Int) {
        guard song != self.song else { return }

        nextSong = song
        layers.fadeOut()
    }

    /// `Sd_BgmControl` while another room loads. The song stops at once, and the next one waits for the room.
    mutating func swap(to song: Int) {
        guard song != self.song, songs.contains(song) else { return }

        layers.stop()
        nextSong = nil
        self.song = song
    }

    /// `Sd_ActiveBgmCheck`. A map with the song of the one before it lets that play on, as loud as it was.
    mutating func goOn(from last: StoryMusic) {
        guard last.song == song, !last.isChanging else { return }

        layers = last.layers
    }

    /// Counts one simulation tick. The rule of the map may change the event flags of the scene.
    mutating func tick(_ scene: inout MusicScene) {
        phase += Self.frameRate
        guard phase >= Self.ticksPerSecond else { return }

        phase -= Self.ticksPerSecond
        scene.raw = frames.tick()
        scene.elapsed = scene.holdsTime ? 0 : scene.raw
        scene.song = song
        scene.isSounding = layers.isSounding
        scene.volumes = layers.volumes
        layers.update(rule.cue(in: &scene), in: scene, isChanging: isChanging)
        if let next = nextSong, !layers.isSounding {
            song = next
            nextSong = nil
        }
    }
}
