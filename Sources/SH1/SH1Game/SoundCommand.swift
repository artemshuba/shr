import SH1Assets

/// What SD_Call does with a number.
enum SoundCommand: Equatable, Sendable {
    case voice, stopVoice, stopMusic
    case sound(StorySounds.Cue), stopSound(StorySounds.Cue)
    case song(Int)

    private static let voices = 0x1000..<0x1700, sounds = 0x500..<0x700, stops = 0x700..<0x900
    /// A stop has the number of its sound and this much more.
    private static let stopOffset = 0x200
    private static let musicStop = 18, voiceStop = 19

    /// Nil for a command that SHR has no use for, such as one that loads a bank.
    init?(_ number: Int) {
        switch number {
        case Self.voices: self = .voice
        case Self.sounds: self = .sound(StorySounds.Cue(rawValue: number))
        case Self.stops: self = .stopSound(StorySounds.Cue(rawValue: number - Self.stopOffset))
        case SoundCatalog.songs: self = .song(number)
        case Self.musicStop: self = .stopMusic
        case Self.voiceStop: self = .stopVoice
        default: return nil
        }
    }
}
