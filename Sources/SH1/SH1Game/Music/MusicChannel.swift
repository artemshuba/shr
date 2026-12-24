import SH1Assets

/// The controllers of one MIDI channel, `MIDI` in EUR libsd/libsd.h.
struct MusicChannel: Sendable {
    static let center = 64
    private static let loudest = 127

    var program = 0
    var volume = loudest
    var expression = loudest
    var pan = center
    var bend = center
    /// `wide_flag_21`
    var isWide = false
    var reverb = MusicEvent.Reverb.byTone
}
