import SH1Assets

/// What an update of Cybil asks for. Places are native Q12.
enum MonsterCybilEvent: Equatable, Sendable {
    /// What her shot or her hands do to Harry.
    struct Blow: Equatable, Sendable {
        let attack: MeleeSweep.Attack
        /// Q12
        let damage: Int
        let push: SIMD3<Int>
        let point: SIMD3<Int>
    }

    case play(CombatCue, at: SIMD3<Int>, volume: Int)
    /// A step, with its pitch in 1/128 of a semitone.
    case step(at: SIMD3<Int>, pitch: Int)
    /// The merry-go-round starts to turn or comes to a stop.
    case turns(Bool)
    /// Harry was running when it did, and stumbles.
    case trip
    case flash(pitch: Int, yaw: Int)
    case hit(Blow)
    /// Whatever has Harry pushes him this way now, damage.position.vz = Q12(1).
    case shove
    /// Her hands around his neck cost him this much, Q12.
    case drain(Int)
}
