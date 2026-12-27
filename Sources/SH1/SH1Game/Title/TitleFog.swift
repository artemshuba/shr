/// The fog that rises behind the main menu: MainMenu_FogUpdate.
///
/// A grid of densities in which every place takes a share of the one below. The lowest row changes at random.
package struct TitleFog: Sendable {
    package static let columns = 21
    /// The rows that take their fog from below, and the first of them in the picture.
    package static let rows = 24, firstVisibleRow = 11
    /// Pictures between two steps, and the steps before the first picture.
    private static let interval = 5, stepsAhead = 30
    /// How dense the lowest row is on average, how far that swings, and how fast in 1/4096 of a turn.
    private static let level = 134, swing = 10, turns = 4...11
    /// Places of the lowest row that are full in each step, and those that are empty.
    private static let fullPlaces = 16, emptyPlaces = 9

    /// Row by row. One more row at the end feeds the others.
    private(set) var densities: [UInt8]
    /// How often the fog has moved.
    package private(set) var steps = 0
    private var angle = 0
    private var picture = 0
    private(set) var random: CombatRandom

    init(random: CombatRandom = CombatRandom()) {
        self.random = random
        densities = [UInt8](repeating: 0, count: (Self.rows + 1) * Self.columns)
        for _ in 0..<Self.stepsAhead { rise() }
    }

    /// The density at a corner of the grid. The upper half of the picture stays clear.
    package func density(row: Int, column: Int) -> Int {
        row < Self.firstVisibleRow ? 0 : Int(densities[row * Self.columns + column])
    }

    /// Counts one picture.
    mutating func tick() {
        if picture.isMultiple(of: Self.interval) { rise() }
        picture += 1
    }

    /// MainMenu_FogScatter
    private mutating func rise() {
        stir()
        densities = Self.spread(densities)
        steps += 1
    }

    /// MainMenu_FogRandomize
    private mutating func stir() {
        func draw(_ range: ClosedRange<Int>) -> Int { range.lowerBound + random.rand16() % range.count }

        angle += draw(Self.turns)
        let level = Self.level + (CombatAngles.sine(angle) * Self.swing) >> 12
        let lowest = Self.rows * Self.columns, places = 0...Self.columns - 1
        for column in places { densities[lowest + column] = UInt8(level) }
        for _ in 0..<Self.fullPlaces { densities[lowest + draw(places)] = .max }
        for _ in 0..<Self.emptyPlaces { densities[lowest + draw(places)] = 0 }
    }

    /// Goes through the places in their order, so each one already sees the new density on its left. The grid has no
    /// edges on its sides: the neighbour of a last column is the first one of the next row.
    static func spread(_ old: [UInt8]) -> [UInt8] {
        var densities = old
        for place in 0..<rows * columns {
            // Nothing stands before the first place. It is far above the picture.
            let left = place == 0 ? 0 : Int(densities[place - 1])
            let sum = Int(densities[place + columns]) + left + Int(densities[place]) + Int(densities[place + 1])
            densities[place] = UInt8(max(0, sum / 4 - 1))
        }
        return densities
    }
}
