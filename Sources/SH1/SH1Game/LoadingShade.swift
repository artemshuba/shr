/// The picture while SysState_LoadArea_Update loads another room or map.
///
/// The world stops on its last picture. Screen_BackgroundMotionBlur redraws that picture at 127/128 on every second
/// vertical blank, and the console drops the fraction, so each RGB555 channel loses one of its 31 levels every 1/25 s.
struct LoadingShade: Sendable {
    /// SECONDS_TO_FRAMES(1), counted in PAL vertical blanks. The disc reads fit within it.
    static let hold = 4096
    private static let levelsPerSecond = 25

    private var elapsed = 0

    var isStarting: Bool { elapsed == 0 }

    /// The levels that every channel has lost.
    var lostLevels: Int { elapsed * Self.levelsPerSecond / 4096 }

    /// Returns true when the new place can appear.
    mutating func tick(raw: Int) -> Bool {
        elapsed += raw
        return elapsed >= Self.hold
    }
}
