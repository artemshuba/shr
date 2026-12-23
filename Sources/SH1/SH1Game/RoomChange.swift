import SH1Assets

/// SysState_LoadArea_Update and the GameBoot_InGameStartup steps for another room of the map.
///
/// The world stops on its last picture while the room loads. Screen_BackgroundMotionBlur
/// redraws that picture at 127/128 on every second vertical blank, so each RGB555 channel
/// loses one of its 31 levels every 1/25 s. SHR darkens it with a uniform black layer instead.
struct RoomChange: Sendable {
    /// SECONDS_TO_FRAMES(1), counted in PAL vertical blanks. The disc reads fit within it.
    static let hold = 4096
    private static let levelsPerSecond = 25
    private static let levels = 31

    let entry: RoomEntry
    private var elapsed = 0

    init(_ entry: RoomEntry) {
        self.entry = entry
    }

    var isStarting: Bool { elapsed == 0 }

    /// Opacity of the black layer in Q12.
    var shade: Int { min(4095, elapsed * Self.levelsPerSecond / Self.levels) }

    /// Returns true when the new room can appear.
    mutating func tick(raw: Int) -> Bool {
        elapsed += raw
        return elapsed >= Self.hold
    }
}
