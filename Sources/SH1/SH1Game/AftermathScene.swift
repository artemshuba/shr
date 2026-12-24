import SH1Assets

/// MapEvent_AirScreamerDeath of MAP0_S01. Harry speaks over the body.
struct AftermathScene: Sendable {
    private var speech: SceneSpeech
    /// Control returns on the tick after the last page.
    private var isOver = false
    /// The message whose voice begins on this tick.
    private(set) var voice: Int?

    var subtitle: String? { speech.subtitle }
    var rollout: TextRollout? { speech.rollout }

    init(_ cafe: CafeTrack) {
        let message = CafeTrack.aftermathMessage
        speech = SceneSpeech([cafe.shout(message)].compactMap(\.self), first: message)
    }

    mutating func completeLine() { speech.completeLine() }

    /// Returns true when Harry can move again.
    mutating func tick(raw: Int, player: inout TownPlayer, collision: TownCollision) -> Bool {
        player.update(Float(raw) / 4096, controls: [], running: false, collision: collision)
        voice = nil
        guard !isOver else { return true }

        let line = speech.say(CafeTrack.aftermathMessage, raw: raw)
        voice = line.voice
        isOver = line.isOver
        return false
    }
}
