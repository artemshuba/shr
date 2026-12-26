@testable import SH1Assets
@testable import SH1Game

/// A riddle, and what solves it: presses of a cursor over a picture, answers to questions, or the discs of a
/// lock.
struct StoryRiddle {
    /// What the cursor of the menus shows is this far from the place that the riddles compare: Gfx_CursorDraw.
    private static let cursorOffset = 8
    /// The keys that have lost their sound, in the order of the poem.
    private static let piano = Self([[-52, 0], [51, 0], [64, 0], [23, 0], [-64, 0]])
    /// The corners of the door of the clock tower for the turtle, the hatter, the cat and the queen.
    private static let plates: [SIMD2<Int>] = [[61, -64], [61, 60], [-62, 60], [-62, -64]]
    /// The letters of ALERT on the round pad.
    private static let alert = Self([[-94, -71], [26, -18], [13, -93], [54, 27], [-69, 84]])

    /// The keys 0886 of the panel at the motel, and the one below that ends the number.
    private static let garage = Self([[-1, 75], [-1, 23], [-1, 23], [51, -30], [51, 75]])

    /// The marks to set on the three faces of the doors that the camera shows, for the first door and the second one:
    /// sharedFunc_800DB60C_7_s01.
    private static let firstMarks = Self([
        [-27, -86], [-1, -86], [25, -86], [-27, -60], [25, -60], [-27, -34], [25, -34],
        [-67, 32], [-93, 58], [-67, 58], [-40, 58], [-67, 84],
        [38, 32], [38, 58], [64, 58], [38, 84], [64, 84], [91, 84],
    ])
    private static let secondMarks = Self([
        [-27, -86], [-1, -86], [25, -86], [-27, -60], [-1, -60], [-27, -34],
        [-40, 32], [-40, 58], [-93, 84], [-67, 84], [-41, 84],
        [38, 32], [91, 32], [38, 58], [64, 58], [38, 84], [64, 84], [91, 84],
    ])

    /// The middles of the buttons for the floors in the lift of the hospital, from the lowest one, and for the floor
    /// that is not there: sharedFunc_800D15F0_3_s01.
    private static let floors: [SIMD2<Int>] = [[0, 88], [0, 60], [0, 33], [0, 5]], hiddenFloor: SIMD2<Int> = [0, -22]

    /// Where to press, in turn.
    let presses: [SIMD2<Int>]
    /// The places of the answers to give, in turn. Afterwards the last one leaves the riddle.
    let answers: [Int]
    /// The numbers that the discs of a lock have to show, from the lowest one.
    let discs: [Int]

    private init(_ presses: [SIMD2<Int>]) { (self.presses, answers, discs) = (presses, [], []) }

    private init(answers: [Int]) { (presses, self.answers, discs) = ([], answers, []) }

    private init(discs: [Int]) { (presses, answers, self.discs) = ([], [], discs) }

    /// One of the nine keys of the panel under the picture in MAP7.
    private init(key: Int) {
        let column = (key - 1) % 3, line = (key - 1) / 3, distance = 35
        self.init([[column * distance - 35, line * distance - 26]])
    }

    /// Where the cursor has to be, or nil after the last press.
    func target(after count: Int) -> SIMD2<Int>? {
        guard presses.indices.contains(count) else { return nil }
        return presses[count] &+ Self.cursorOffset
    }

    /// What each button of a lift is for a row that opens its panel. Nil for any other row.
    static func lift(of location: Location, row: MapEvent) -> [Self]? {
        switch (location, row.row) {
        case (Location(MapName(3, 1)), 22): (floors + [hiddenFloor]).map { Self([$0]) }
        case (Location(MapName(3, 3)), 9), (Location(MapName(3, 4)), 14), (Location(MapName(3, 5)), 6):
            floors.map { Self([$0]) }
        case (Location(MapName(7, 1)), 118), (Location(MapName(7, 2)), 153): floors.dropFirst().map { Self([$0]) }
        default: nil
        }
    }

    /// The riddle that a row of a map opens.
    static func riddle(of location: Location, row: MapEvent) -> Self? {
        let firstPlate = 103
        switch (location, row.row) {
        case (Location(MapName(1, 1)), 7): return piano
        // One turn of a ring takes the other half as far. Both have to show their gaps.
        case (Location(MapName(1, 2)), 16): return Self(answers: [1])
        case (Location(MapName(1, 2)), 17): return Self(answers: [0, 0])
        case (Location(MapName(3, 3)), 78...81): return row.requiredItem.map { Self([plates[$0 - firstPlate]]) }
        // func_800EBA40
        case (Location(MapName(5, 1)), 13...14): return garage
        // func_800EBF70
        case (Location(MapName(5, 1)), 8): return Self(discs: [3, 7, 4, 0])
        case (Location(MapName(7, 1)), 50), (Location(MapName(7, 2)), 12): return alert
        case (Location(MapName(7, 1)), 153): return firstMarks
        case (Location(MapName(7, 1)), 156): return secondMarks
        case (Location(MapName(7, 1)), 58), (Location(MapName(7, 2)), 129): return Self(key: 4)
        case (Location(MapName(7, 1)), 62), (Location(MapName(7, 2)), 133): return Self(key: 8)
        case (Location(MapName(7, 1)), 63), (Location(MapName(7, 2)), 134): return Self(key: 6)
        default: return nil
        }
    }
}
