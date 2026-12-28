import Testing
@testable import SH1Game

/// The sound driver between two voices, without a disc. The pauses are those of the café in PCSX-Redux.
struct VoiceStreamTests {
    private static let picture = MapVisit.pictureLength

    /// What the driver does until a voice begins.
    private struct Wait {
        var pictures = 0
        var levels = [Float]()
        /// The picture without anything left of the last voice.
        var silence: Int?
        var states = [VoiceStream.State]()
    }

    private static func line(_ command: Int, seconds: Double = 3) -> VoiceStream.Line {
        VoiceStream.Line(source: .command(command), volume: 84, length: Int(seconds * 4096))
    }

    private static func waitForVoice(_ stream: inout VoiceStream) -> Wait {
        var wait = Wait()
        while wait.pictures < 100 {
            stream.tick(raw: picture, picture: picture)
            wait.pictures += 1
            if stream.beginning != nil { return wait }

            if stream.falls && wait.silence == nil { wait.silence = wait.pictures }
            if wait.levels.last != stream.level { wait.levels.append(stream.level) }
            if wait.states.last != stream.state { wait.states.append(stream.state) }
        }
        return wait
    }

    /// Runs a voice for a time, and turns the page as Gfx_MapMsg_Draw does.
    private static func turn(after seconds: Double) -> Wait {
        var stream = VoiceStream()
        stream.play(line(1))
        _ = waitForVoice(&stream)
        for _ in 0..<Int(seconds * 25) { stream.tick(raw: picture, picture: picture) }
        stream.stop()
        stream.play(line(2))
        return waitForVoice(&stream)
    }

    @Test func firstVoiceWaitsForTheDisc() {
        var stream = VoiceStream()
        #expect(stream.state == .isSilent)

        stream.play(Self.line(1))
        // The driver counts it as playing until it has made room.
        #expect(stream.state == .plays)
        let wait = Self.waitForVoice(&stream)
        // Four steps of a stop, eight of the start and eight blanks of the way.
        #expect(wait.pictures == 16 && wait.states == [.plays, .isPending, .works])
        #expect(stream.beginning == Self.line(1) && stream.level == 1 && stream.state == .plays)
    }

    @Test func lastVoiceFadesBeforeTheNext() {
        let wait = Self.turn(after: 1)
        let volumes: [Float] = [84, 60, 36, 12, 0]
        #expect(wait.levels == volumes.map { $0 / 84 })
        #expect(wait.silence == 5)
        // The two stops of a page that turns.
        #expect(wait.pictures == 23)
    }

    @Test func voiceThatIsOverNeedsNoFade() {
        #expect(Self.turn(after: 5).pictures == 20)
    }

    @Test func voiceEndsOnItsOwn() {
        var stream = VoiceStream()
        stream.play(Self.line(1, seconds: 1))
        _ = Self.waitForVoice(&stream)
        var pictures = 0
        while stream.state != .isSilent, pictures < 100 {
            stream.tick(raw: Self.picture, picture: Self.picture)
            pictures += 1
        }
        // A second and the seven steps of the stop.
        #expect((33...34).contains(pictures), "\(pictures)")
    }

    @Test func preparedVoiceSavesTheWay() {
        var stream = VoiceStream()
        stream.prepare(Self.line(1))
        #expect(stream.state == .isPending)
        for _ in 0..<20 { stream.tick(raw: Self.picture, picture: Self.picture) }
        #expect(stream.state == .isSilent)

        stream.play(Self.line(1))
        #expect(Self.waitForVoice(&stream).pictures == 12)
    }

    @Test func stopTakesTheWaitingVoiceAway() {
        var stream = VoiceStream()
        stream.play(Self.line(1))
        stream.stop()
        #expect(Self.waitForVoice(&stream).pictures == 100 && stream.state == .isSilent)
    }
}
