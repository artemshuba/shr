import SH1Assets

/// What the story and the fights ask of ``VoiceStream``, and what the host hears of it.
extension World {
    /// SD_Call with a voice of ``MapScene/media``.
    mutating func speak(cue: Int) { voices.play(line(cue: cue)) }

    /// SD_Call with the number of a voice.
    mutating func speak(command: Int) { voices.play(voiceLine(.command(command), number: command)) }

    mutating func prepareVoice(cue: Int) { voices.prepare(line(cue: cue)) }

    func voiceLine(_ source: VoiceStream.Source, number: Int) -> VoiceStream.Line {
        VoiceStream.Line(
            source: source, volume: SoundLevels(activeOptions).level(ofLine: number), length: map.voiceTime(number))
    }

    private func line(cue: Int) -> VoiceStream.Line {
        let commands = map.media?.commands ?? []
        return voiceLine(.cue(cue), number: commands.indices.contains(cue) ? commands[cue] : 0)
    }

    /// The host leaves a scene at once, with the voice that is on.
    mutating func cutVoice() {
        voices = VoiceStream()
        voiceCue = nil
        voiceCommand = nil
        stopsVoice = true
    }

    mutating func advanceVoices(raw: Int) {
        voices.tick(raw: raw, picture: hidesWorld ? MapVisit.worldlessLength : MapVisit.pictureLength)
        if voices.falls { stopsVoice = true }
        switch voices.beginning?.source {
        case .cue(let cue): voiceCue = cue
        case .command(let number): voiceCommand = number
        case nil: break
        }
    }
}
