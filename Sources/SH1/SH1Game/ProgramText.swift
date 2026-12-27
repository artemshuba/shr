import SH1Assets

/// Gfx_MapMsg_Draw for a scene that ``MapProgram`` runs. The scene asks for its message again with every picture.
struct ProgramText: Sendable {
    private enum Content: Sendable {
        case pages([StoryPage], index: Int)
        case question(PromptReader)
        /// The map has no such message.
        case nothing
    }

    /// The message that is on.
    private var message: Int?
    private var content = Content.nothing
    /// What the message asks after its last page.
    private var prompt: StoryPrompt?
    private var typing: TextRollout?
    /// `mapMsgTimer`: Q12 seconds that a page has left. Nil until the page has shown once, or if it has no limit.
    private var remaining: Int?
    /// Whether the last picture has shown all of the page.
    private var isComplete = false
    /// Whether the scene has asked for the message in this picture.
    private(set) var isShown = false
    /// The sound of a press in this picture.
    private(set) var sound: StorySounds.Cue?
    /// Whether the voice of a page ends in this picture.
    private(set) var stopsVoice = false

    var page: StoryPage? {
        guard isShown, typing != nil, case .pages(let pages, let index) = content else { return nil }

        return pages[index]
    }
    var question: PromptReader? {
        guard isShown, case .question(let reader) = content, reader.rollout != nil else { return nil }

        return reader
    }
    var rollout: TextRollout? { page == nil ? question?.rollout : typing }

    /// The next picture shows only what the scene asks for again.
    mutating func beginPicture() {
        isShown = false
        sound = nil
        stopsVoice = false
    }

    /// - Parameter isSilent: Whether Harry agrees without a sound.
    mutating func read(
        _ message: Int, isSilent: Bool, from story: MapStory, raw: Int, keys: [PromptReader.Key]
    ) -> ProgramRequest.MessageAnswer {
        isShown = true
        if self.message != message {
            open(message, of: story)
            return .turns
        }

        switch content {
        case .pages(let pages, let index): return read(pages, at: index, raw: raw, keys: keys)
        case .question(var reader):
            let press = reader.tick(raw: raw, keys: keys)
            content = .question(reader)
            sound = isSilent && press.answer != nil && press.sound == .accepts ? nil : press.sound
            guard let answer = press.answer else { return .goesOn }

            self.message = nil
            return .answers(answer.rawValue)
        case .nothing:
            self.message = nil
            return .ends
        }
    }

    private mutating func open(_ message: Int, of story: MapStory) {
        self.message = message
        prompt = story.question(message)
        let pages = story.pages(from: message)
        if let first = pages.first {
            content = .pages(pages, index: 0)
            begin(first)
        } else if let prompt {
            ask(prompt)
        } else {
            content = .nothing
        }
    }

    private mutating func ask(_ prompt: StoryPrompt) {
        var reader = PromptReader(prompt)
        // The call that sets the question up.
        _ = reader.tick(raw: 0, keys: [])
        content = .question(reader)
    }

    private mutating func begin(_ page: StoryPage) {
        typing = TextRollout(page.text)
        remaining = nil
        isComplete = false
    }

    private mutating func read(
        _ pages: [StoryPage], at index: Int, raw: Int, keys: [PromptReader.Key]
    ) -> ProgramRequest.MessageAnswer {
        let page = pages[index], isPressed = keys.contains { $0 != .up && $0 != .down }
        typing?.advance(raw: raw)
        remaining = remaining.map { max(0, $0 - raw) }
        if isComplete {
            if isPressed && page.isSkippable || remaining == 0 { return turn(pages, from: index) }
        } else if isPressed {
            typing?.complete()
        }

        // The text brings its timer along as it is drawn.
        if remaining == nil { remaining = page.duration.map { Int($0 * 4096) } }
        isComplete = typing?.isComplete == true
        return .goesOn
    }

    private mutating func turn(_ pages: [StoryPage], from index: Int) -> ProgramRequest.MessageAnswer {
        if index + 1 < pages.count {
            content = .pages(pages, index: index + 1)
            begin(pages[index + 1])
        } else if let prompt {
            ask(prompt)
        } else {
            message = nil
            stopsVoice = true
            return .ends
        }

        guard !pages[index].sharesVoice else { return .goesOn }

        stopsVoice = true
        return .turns
    }
}
