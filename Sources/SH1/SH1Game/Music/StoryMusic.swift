/// The music of a story map on the simulation clock.
///
/// `Bgm_Update` runs once for each frame of the original. SHR updates the layers at the
/// nominal 25 PAL frames a second. The world skips ``tick(flags:isDead:)`` whenever the original
/// stops its frames, during the movie and while a room loads. The volumes hold then and the
/// song plays on.
struct StoryMusic: Sendable {
    private static let frameRate = 25
    private static let ticksPerSecond = 120

    private var layers = MusicLayers()
    private var frames = EventClock(hz: frameRate)
    /// Starts full, so that the first tick is a frame.
    private var phase = ticksPerSecond - frameRate

    var mix: MusicMix? { layers.mix }

    /// Counts one simulation tick. `flags` are the event flags that are set.
    /// - Parameter isDead: Whether Harry has just lost his last health.
    mutating func tick(flags: Set<Int>, isDead: Bool = false) {
        phase += Self.frameRate
        guard phase >= Self.ticksPerSecond else { return }

        phase -= Self.ticksPerSecond
        layers.update(.crashSite(flags: flags, isDead: isDead), raw: frames.tick())
    }
}
