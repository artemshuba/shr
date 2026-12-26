/// An enemy that a scene has brought and that SHR moves itself. The function goes on writing to its character, and SHR
/// looks there for what it wants.
struct SceneEnemy: Sendable, Equatable {
    /// Its place in the memory of the console.
    let slot: Int
    /// Its row in the table of the enemies.
    let row: Int
    /// `e_CharaId`
    let character: Int
    /// Whether the game has heard that the scene lets it go.
    var isReleased = false
}
