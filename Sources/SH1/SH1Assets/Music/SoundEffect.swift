import Foundation

/// One sound of a bank with the volumes and the pitch that `SdUtKeyOnV` gives it.
package struct SoundEffect: Sendable {
    /// Neutral positions of the bank, program and tone add up to 64 above this.
    private static let panOffset = 0x80
    private static let center = 64
    private static let farRight = 127

    package let note: Int
    package let tone: SoundTone
    package let sample: VoiceSample
    /// The volume of the bank, the program and the tone on each side, where 0x4000 is full.
    package let left, right: Int

    /// Every step rounds down. The volume of the bank counts twice, as in the original.
    init(note: Int, tone: SoundTone, program: SoundProgram, bank: SoundBank) {
        self.note = note
        self.tone = tone
        sample = bank.samples[tone.sample]

        let level = (bank.volume * program.volume * tone.volume) >> 7
        let pan = min(Self.farRight, max(0, bank.pan + program.pan + tone.pan - Self.panOffset))
        var left = level, right = level
        if pan >= Self.center {
            left = ((Self.center - (pan & 0x3f)) * level * 2) >> 7
        } else {
            right = (pan * level * 2) >> 7
        }
        self.left = (left * bank.volume) >> 7
        self.right = (right * bank.volume) >> 7
    }
}

extension SoundBank {
    /// `SdVoKeyOn` plays every tone of the program with this note. Most effects have only one.
    ///
    /// - Parameter tone: Which of them, and how many there are.
    package func effect(
        program index: Int, note: Int, tone: (index: Int, count: Int) = (0, 1)
    ) throws -> SoundEffect {
        guard programs.indices.contains(index) else { throw FormatError("Missing sound program.") }

        let tones = programs[index].tones.filter { $0.notes.contains(note) }
        guard tones.count == tone.count else { throw FormatError("Unexpected sound tones.") }

        return SoundEffect(note: note, tone: tones[tone.index], program: programs[index], bank: self)
    }

    /// `SdVoKeyOn` plays every tone of the program with this note.
    func effects(program index: Int, note: Int) throws -> [SoundEffect] {
        guard programs.indices.contains(index) else { throw FormatError("Missing sound program.") }

        return programs[index].tones.filter { $0.notes.contains(note) }
            .map { SoundEffect(note: note, tone: $0, program: programs[index], bank: self) }
    }
}
