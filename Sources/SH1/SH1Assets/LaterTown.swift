import Foundation

/// The town that Harry comes back to. Sd_AmbienceControl gives it another ambience as the story goes on.
enum LaterTown {
    static let map = MapName(2, 0)
    /// `ambienceIdx` in the overlay.
    private static let ambience = 0x19
    private static let early: UInt8 = 4, late: UInt8 = 11
    /// EventFlag_133 and EventFlag_181.
    private static let lateFlags: Set<Int> = [133, 181]

    static func setAmbience(in overlay: inout Data, after flags: Set<Int>) {
        guard overlay.count > ambience else { return }

        overlay[overlay.startIndex + ambience] = flags.isDisjoint(with: lateFlags) ? early : late
    }
}
