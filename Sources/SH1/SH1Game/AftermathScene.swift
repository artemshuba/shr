import SH1Assets

/// MapEvent_AirScreamerDeath of MAP0_S01. Harry speaks over the body.
struct AftermathScene: Sendable {
    private var speech: SceneSpeech
    /// Control returns on the tick after the last page.
    private var isOver = false
    /// The message whose voice this tick asks for, and whether it ends the last one first.
    private(set) var voice: Int?
    private(set) var stopsVoice = false

    var subtitle: String? { speech.subtitle }
    var rollout: TextRollout? { speech.rollout }

    init(_ cafe: CafeTrack) {
        let message = CafeTrack.aftermathMessage
        speech = SceneSpeech([cafe.shout(message)].compactMap(\.self), first: message)
    }

    mutating func completeLine() { speech.completeLine() }

    /// Returns true when Harry can move again.
    mutating func tick(
        raw: Int, voices: VoiceStream.State, player: inout TownPlayer, collision: TownCollision
    ) -> Bool {
        speech.voice = voices
        player.rest(Float(raw) / 4096, collision: collision)
        voice = nil
        stopsVoice = false
        guard !isOver else { return true }

        let line = speech.say(CafeTrack.aftermathMessage, raw: raw)
        voice = line.voice
        stopsVoice = line.stopsVoice
        isOver = line.isOver
        return false
    }
}
