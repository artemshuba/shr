import Testing
@testable import SH1Assets
@testable import SH1Game

/// The voiced lines of a scene, without a disc. {J1} pages end by a press, {J0} pages only by their time.
struct SceneSpeechTests {
    private static let raw = 164
    private static let messages = [
        StoryMessage(text: "Wait.", duration: 2, endsGroup: true, isInstant: false),
        StoryMessage(text: "The first page.", duration: 60, endsGroup: false, isInstant: false, isSkippable: true),
        StoryMessage(text: "The second page.", duration: 60, endsGroup: true, isInstant: false, isSkippable: true),
    ]

    /// Presses once and goes on until the page has changed or two seconds are over.
    private static func press(_ speech: inout SceneSpeech, _ message: Int) -> (isOver: Bool, voices: [Int]) {
        var voices = [Int]()
        speech.completeLine()
        for _ in 0..<5 {
            let line = speech.say(message, raw: raw)
            voices += line.voice.map { [$0] } ?? []
            if line.isOver { return (true, voices) }
        }
        return (false, voices)
    }

    @Test func secondPressTurnsThePage() {
        var speech = SceneSpeech(Self.messages, first: 10)
        #expect(speech.say(11, raw: Self.raw).voice == 11 && speech.subtitle == "The first page.")
        // The first press shows all of the text.
        #expect(speech.rollout?.isComplete == false)
        #expect(Self.press(&speech, 11).voices.isEmpty && speech.rollout?.isComplete == true)
        #expect(speech.subtitle == "The first page.")

        let turned = Self.press(&speech, 11)
        #expect(!turned.isOver && turned.voices == [12] && speech.subtitle == "The second page.")
        #expect(!Self.press(&speech, 11).isOver)
        #expect(Self.press(&speech, 11).isOver && speech.subtitle == nil)
    }

    @Test func otherPagesKeepTheirTime() {
        var speech = SceneSpeech(Self.messages, first: 10), ticks = 0
        while !speech.say(10, raw: Self.raw).isOver, ticks < 200 {
            speech.completeLine()
            ticks += 1
        }
        // Two seconds at 25 pictures a second.
        #expect((49...52).contains(ticks), "\(ticks)")
    }
}
