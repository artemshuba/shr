import SH1Assets

/// `Event_DisplayMapMsgWithAudio`: the voiced lines of a scene, a group at a time.
struct SceneSpeech: Sendable {
    /// What the scene has to do after a tick, in this order.
    struct Line: Equatable, Sendable {
        /// SD_Call(19). The voice of the last page ends, whether or not all of it has been heard.
        var stopsVoice = false
        /// The message whose voice the scene asks for.
        var voice: Int?
        /// Whether the group is over.
        var isOver = false
    }

    private let messages: [StoryMessage]
    /// The message index of the first line.
    private let first: Int
    private var dialogue: Dialogue?

    /// What the voices do in this tick. Nil for a host that does not wait for them.
    var voice: VoiceStream.State?

    var subtitle: String? { dialogue?.text }
    var rollout: TextRollout? { dialogue?.rollout }

    init(_ messages: [StoryMessage], first: Int) {
        self.messages = messages
        self.first = first
    }

    /// Speaks the group that starts with this message.
    ///
    /// - Parameter isVoiced: Whether the voice belongs to the text: Event_DisplayMapMsg shows it on its own.
    mutating func say(_ message: Int, raw: Int, isVoiced: Bool = true) -> Line {
        let isNew = dialogue == nil
        var current = dialogue ?? Dialogue(page: message - first)
        let step = current.poll(raw: raw, messages: messages, voice: isVoiced ? voice : nil)
        dialogue = step == .ends ? nil : current
        guard isVoiced else { return Line(isOver: step == .ends) }

        return switch step {
        case .goesOn: Line()
        case .turns: Line(stopsVoice: !isNew, voice: current.page + first)
        case .ends: Line(stopsVoice: true, isOver: true)
        }
    }

    /// See ``Dialogue/complete()``.
    mutating func completeLine() { dialogue?.complete() }

    mutating func stop() { dialogue = nil }
}
