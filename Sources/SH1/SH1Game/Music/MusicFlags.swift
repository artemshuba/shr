/// What a map wants to hear of its song at one update, `e_BgmFlags`.
struct MusicFlags: OptionSet, Sendable {
    /// `BgmFlag_Layer1`. The song and all its layers fall silent, whatever else is set.
    static let silence = MusicFlags(rawValue: 1)
    /// Layers 1...7.
    static let allLayers = MusicFlags(rawValue: 0xfe)
    /// `BgmFlag_KeepAlive`. The noise of the radio does not lower the song.
    static let ignoresRadio = MusicFlags(rawValue: 1 << 8)
    /// `BgmFlag_MuteAll`. The song ends once it cannot be heard any more.
    static let ends = MusicFlags(rawValue: 1 << 9)

    let rawValue: Int

    /// Layers 1...7, which the original calls `BgmFlag_Layer2` to `BgmFlag_Layer8`.
    static func layers(_ numbers: Int...) -> MusicFlags {
        MusicFlags(rawValue: numbers.reduce(0) { $0 | 1 << $1 })
    }
}
