import SH1Assets

/// What the original keeps in a save, and takes from one map to the next.
package struct StorySave: Sendable {
    /// The event flags, which all maps share.
    package let flags: Set<Int>
    let position: SIMD2<Float>
    let yaw: Float
    /// Whether the camera waits in the doorway first.
    var hasDoorCamera = false
    let belongings: Belongings
    let condition: StoryCondition
    /// `mapEnemyStates`: one bit for each enemy of a map that has not died for good. All of them for a map without any.
    var livingEnemies = [MapName: UInt32]()
    /// How often the game has been saved.
    var saveCount = 0
    /// Seconds.
    var playTime = 0.0
    var playthrough = Playthrough()
    /// The sounds of the door that Harry comes through.
    var door = MapEvent.MapSound.silent
    /// The music of the map that Harry leaves. It goes on if the next one has the same song.
    var music: StoryMusic?
    /// The random numbers go on from here. Nil for what comes from a file, which does not hold them.
    package var random: CombatRandom?
    package var weaponInHand: Weapon? { condition.weaponInHand }
}
