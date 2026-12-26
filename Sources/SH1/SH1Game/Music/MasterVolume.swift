/// `globalVolumeGame`, which a pause fades out and in again: the end of Sd_TaskPoolExecute.
package struct MasterVolume: Sendable {
    /// Q7, cut to the register.
    package static let full = 127
    /// What each picture takes away or gives back.
    private static let fall = 8, rise = 4
    /// Pictures in a second: `g_IntervalVBlanks` is two during the game.
    private static let frameRate = 25
    private static let second = 4096

    package private(set) var level = Self.full
    /// Parts of a picture, in 1/4096.
    private var phase = 0

    mutating func advance(raw: Int, isMuted: Bool) {
        phase += raw * Self.frameRate
        while phase >= Self.second {
            phase -= Self.second
            level = isMuted ? max(0, level - Self.fall) : min(Self.full, level + Self.rise)
        }
    }
}
