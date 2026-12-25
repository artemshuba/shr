import SHCore
import SH1Assets
import simd

/// Numbered encounter slots. The number stays stable through knockdown, death
/// and retirement: camera, traces, effect owners and the renderer use it.
///
/// Group-wide sight and replies live with the slots. Replacing the encounter
/// on restart resets both, even when the preset is unchanged.
struct CombatEnemyGroup: Sendable {
    /// Any enemy closer than this wakes the group, metres.
    private static let wakeDistance: Float = 4

    private(set) var enemies: [any CombatEnemy]
    private var awake = false
    private var pack = EnemyPack()

    var obstacles: [ActorCylinder] { enemies.filter(\.isSolid).flatMap(\.obstacles) }

    init(_ enemies: [any CombatEnemy]) {
        self.enemies = enemies
    }

    subscript(_ slot: Int) -> any CombatEnemy { enemies[slot] }

    /// The total of one attack. Each enemy reads it once, on its own update.
    mutating func take(_ damage: EnemyDamage, in slot: Int) {
        enemies[slot].take(damage)
    }

    mutating func add(_ enemy: any CombatEnemy) { enemies.append(enemy) }

    /// Another enemy takes a slot.
    mutating func put(_ enemy: any CombatEnemy, in slot: Int) {
        enemies[slot] = enemy
        pack.leave(slot)
    }

    /// Slots of leaders that call for help.
    mutating func takeCallers() -> [Int] { pack.takeCallers() }

    /// Changes the first enemy of a kind.
    mutating func direct<Enemy: CombatEnemy>(_ kind: Enemy.Type, _ change: (inout Enemy) -> Void) {
        guard let slot = enemies.firstIndex(where: { $0 is Enemy }), var enemy = enemies[slot] as? Enemy else {
            return
        }

        change(&enemy)
        enemies[slot] = enemy
    }

    func holder(in slot: Int) -> (any HoldingEnemy)? {
        enemies[slot] as? any HoldingEnemy
    }

    mutating func stopHolder(in slot: Int) {
        guard var enemy = holder(in: slot) else { return }

        enemy.stop()
        enemies[slot] = enemy
    }

    /// Each slot sees changes made by earlier slots, including protection
    /// from a hit. Damage and blood draws precede post-motion sound draws.
    mutating func advance(_ frame: EnemyFrame, harry: inout PlayerInjury, field: inout CombatField) {
        let point = frame.player.groundPosition
        awake = awake || frame.armed || enemies.contains { simd_distance($0.point, point) < Self.wakeDistance }
        pack.watch(frame.player, step: frame.step)

        for slot in enemies.indices {
            field.random.actor = slot
            let turn = turn(slot, frame: frame, harry: harry)
            let strike = enemies[slot].update(turn, pack: &pack, harry: &harry, field: &field)
            deliverCall(from: slot)
            if let strike { apply(strike, turn: turn, harry: &harry, field: &field) }
            enemies[slot].speak(turn, field: &field)
            field.random.actor = nil
        }
    }

    private func turn(_ slot: Int, frame: EnemyFrame, harry: PlayerInjury) -> EnemyTurn {
        let vulnerable = harry.protection == nil
        let others = enemies.indices.filter { $0 != slot && enemies[$0].isSolid }
        var frame = frame
        frame.collision = frame.collision.surrounding(enemyAt: enemies[slot].point)

        return EnemyTurn(
            frame: frame, slot: slot,
            obstacles: others.flatMap { enemies[$0].obstacles },
            slotsBefore: others.filter { $0 < slot }.reduce(0) { $0 + enemies[$1].obstacles.count },
            awake: awake, vulnerable: vulnerable,
            mayLeap: vulnerable && !enemies.contains(where: \.leaping))
    }

    private mutating func deliverCall(from slot: Int) {
        guard let call = pack.takeCall() else { return }

        for other in enemies.indices where other != slot { enemies[other].hear(call, pack: &pack) }
    }

    private func apply(
        _ strike: EnemyStrike, turn: EnemyTurn, harry: inout PlayerInjury, field: inout CombatField
    ) {
        for (index, point) in strike.points.enumerated() {
            let damage = strike.damage(random: &field.random)
            guard damage > 0 else { continue }

            harry.contact(
                damage, from: turn.slot, sound: strike.sound, attack: strike.attack.rawValue,
                push: index == 0 ? strike.push : .zero)
            guard strike.bleeds, strike.attack.bloodSize > 0 else { continue }

            field.bleed(
                at: point, size: strike.attack.bloodSize, owner: -1, blood: .harry,
                anchor: turn.player.bloodAnchor, on: turn.collision)
        }
    }
}
