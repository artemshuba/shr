import SHCore
import SH1Assets

/// The encounter as one slot sees it at the start of its update.
struct EnemyTurn {
    let frame: EnemyFrame
    let slot: Int
    /// The other collidable slots, moved by the earlier updates of this pass. Collision_CollidableCharasGet
    /// lists them in slot order and Harry after them. Keep that order: ``TownCollision/sweep`` depends on it.
    let obstacles: [ActorCylinder]
    /// How many ``obstacles`` come from slots before this one.
    let slotsBefore: Int
    let awake: Bool
    /// CharaFlag_Unk4 is clear, so a new attack can reach Harry.
    let vulnerable: Bool
    /// Harry is vulnerable and no enemy holds ``CombatEnemy/leaping``.
    let mayLeap: Bool

    var step: CombatStep { frame.step }
    var player: TownPlayer { frame.player }
    var collision: TownCollision { frame.collision }
    /// Aimed at or being finished. A dead enemy stays until this ends.
    var targeted: Bool { frame.target == slot || frame.finisher?.slot == slot }
    /// The shift of Harry's inner volume during a finishing move, Q12.
    var box: SIMD2<Int> { frame.finisher?.box ?? .zero }

    /// Harry's volumes at this moment. A hold narrows and shifts them, and they are flat while he lies.
    func harry(_ injury: PlayerInjury) -> ActorCylinder {
        if injury.isSwallowed {
            var body = ActorCylinder.harry(player.position)
            body.inner = .harry(player.position, radius: 0)
            return body
        }

        if let thrown = injury.thrown { return .harry(player.position, thrown: thrown.body) }

        return injury.pin.map { .harry(player.position, pinned: $0.body) } ?? .harry(player.position, box: box)
    }
}
