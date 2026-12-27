import Testing
@testable import SH1Assets

/// What a riddle makes of the presses of a cursor. PAL SLES-01514 did the same in PCSX-Redux.
struct RiddleAnswer: CustomTestStringConvertible {
    let title: String
    let location: Location
    let row: Int
    var flags: Set<Int> = []
    var item: Int?
    /// Whether the row asks first whether Harry wants to try.
    var asks = false
    let presses: [SIMD2<Int>]
    /// The event flags that tell the outcomes apart, and those of them that are set in the end.
    let watched: Set<Int>
    let result: Set<Int>

    var testDescription: String { title }

    /// The lower and upper keys of the piano in the school.
    private static let song: [SIMD2<Int>] = [[-44, 8], [59, 8], [72, 8], [31, 8], [-56, 8]]
    /// The letters of ALERT.
    private static let alert: [SIMD2<Int>] = [[-86, -63], [34, -10], [21, -85], [62, 35], [-61, 92]]
    /// The keys 0, 8, 6 and the one that ends the number.
    private static let zero: SIMD2<Int> = [7, 83], eight: SIMD2<Int> = [7, 31], six: SIMD2<Int> = [59, -22]
    private static let enter: SIMD2<Int> = [59, 83]
    /// Two corners of the door of the hospital, for the turtle and the hatter.
    private static let corners: [SIMD2<Int>] = [[69, -56], [69, 68]]
    private static let school = Location(MapName(1, 1)), clinic = Location(MapName(3, 3))
    private static let motel = Location(MapName(5, 1)), nowhere = Location(MapName(7, 1))

    static let all: [Self] = [
        Self(title: "piano", location: school, row: 7, asks: true, presses: song, watched: [75], result: [75]),
        Self(
            title: "piano after a false start", location: school, row: 7, asks: true, presses: song.prefix(1) + song,
            watched: [75], result: [75]),
        Self(
            title: "piano without the last key", location: school, row: 7, asks: true, presses: song.dropLast(),
            watched: [75], result: []),
        Self(
            title: "garage", location: motel, row: 13, presses: [zero, eight, eight, six, enter], watched: [387],
            result: [387]),
        Self(
            title: "garage with a short number", location: motel, row: 13, presses: [zero, eight, eight, enter],
            watched: [387], result: []),
        Self(title: "round pad", location: nowhere, row: 50, presses: alert, watched: [488], result: [488]),
        Self(
            title: "round pad backwards", location: nowhere, row: 50, presses: alert.reversed(), watched: [488],
            result: []),
        Self(
            title: "plate in its corner", location: clinic, row: 78, item: 103, presses: [corners[0]],
            watched: [265, 266], result: [265]),
        Self(
            title: "plate in another corner", location: clinic, row: 78, item: 103, presses: [corners[1]],
            watched: [265, 266], result: [266]),
        Self(
            title: "plate that goes back", location: clinic, row: 82, flags: [265], presses: [corners[0]],
            watched: [265, 266], result: []),
        Self(
            title: "plate that Harry keeps", location: clinic, row: 78, item: 103, presses: [], watched: [265, 266],
            result: []),
    ]
}
