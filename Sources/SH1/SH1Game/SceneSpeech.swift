import SH1Assets

/// `Event_DisplayMapMsgWithAudio`: the voiced lines of a scene, a group at a time.
struct SceneSpeech: Sendable {
    private let messages: [StoryMessage]
    /// The message index of the first line.
    private let first: Int
    private var dialogue: Dialogue?
    /// The page whose voice has started.
    private var voiced = -1

    var subtitle: String? { dialogue?.text }
    var rollout: TextRollout? { dialogue?.rollout }

    init(_ messages: [StoryMessage], first: Int) {
        self.messages = messages
        self.first = first
    }

    /// Speaks the group that starts with this message.
    ///
    /// - Returns: Whether the group is over, and the message whose voice begins.
    mutating func say(_ message: Int, raw: Int) -> (isOver: Bool, voice: Int?) {
        var current = dialogue ?? Dialogue(page: message - first)
        let isOver = current.poll(raw: raw, messages: messages)
        var voice: Int?
        if current.text != nil, current.page != voiced {
            voiced = current.page
            voice = voiced + first
        }
        dialogue = isOver ? nil : current
        return (isOver, voice)
    }

    /// A press shows the whole page. Its voice cannot be skipped.
    mutating func completeLine() { dialogue?.complete() }

    mutating func stop() { dialogue = nil }
}
