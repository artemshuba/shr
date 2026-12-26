import SH1Assets

/// The word over the world that stands still: SysState_GamePaused_Update.
///
/// The pause is a page of ``GameMenu`` like any other. What it shows and which buttons it takes is decided here and
/// in the picture of the host alone, so another page can take its place.
package struct PauseScreen: Sendable {
    package static let text = "PAUSED"
    /// Where the word starts, in pixels from the middle of the picture.
    package static let corner = SIMD2(125, 104) &- SIMD2(160, 112)
    /// The bit of the Q12 clock that hides the word, for half of each second.
    private static let blinkBit = 11

    /// Q12 seconds since the pause has begun.
    private var clock = 0

    package var showsText: Bool { clock >> Self.blinkBit & 1 == 0 }

    /// - Parameter presses: What has gone down since the last tick.
    /// - Returns: Whether the game goes on.
    mutating func tick(raw: Int, presses: Set<MenuButton>) -> Bool {
        clock += raw
        return presses.contains(.pause)
    }
}
