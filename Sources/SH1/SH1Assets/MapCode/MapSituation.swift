/// What the functions of a map can ask about the game.
package struct MapSituation: Sendable, Equatable {
    /// The event flags that are set.
    package var flags: Set<Int>
    /// How many of each thing Harry carries, by its number. An empty gun is there with a zero.
    package var items: [Int: Int]
    /// Where Harry stands, in metres on the axes of the renderer.
    package var position: SIMD2<Float>
    /// `e_GameDifficulty`: -1 is easy, 0 normal and 1 hard.
    package var difficulty: Int
    /// One bit for each row of the map's enemies that still lives.
    package var enemies: UInt32

    package init(
        flags: Set<Int> = [], items: [Int: Int] = [:], position: SIMD2<Float> = .zero, difficulty: Int = 0,
        enemies: UInt32 = .max
    ) {
        self.flags = flags
        self.items = items
        self.position = position
        self.difficulty = difficulty
        self.enemies = enemies
    }
}
