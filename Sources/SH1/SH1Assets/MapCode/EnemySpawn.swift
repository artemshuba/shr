/// One row of a map's enemies, `s_SpawnInfo`.
package struct EnemySpawn: Sendable, Equatable {
    package let row: Int
    /// `e_CharaId`
    package let character: Int
    /// In metres on the axes of the renderer.
    package let position: SIMD2<Float>
    /// Zero faces -Z in the renderer.
    package let yaw: Float
    /// `stateStep`, what the enemy does first. Never zero.
    package let start: Int
    /// The easiest game that has it.
    package let difficulty: Int

    package init(row: Int, character: Int, position: SIMD2<Float>, yaw: Float, start: Int, difficulty: Int) {
        self.row = row
        self.character = character
        self.position = position
        self.yaw = yaw
        self.start = start
        self.difficulty = difficulty
    }
}
