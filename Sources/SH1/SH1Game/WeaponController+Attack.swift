import SHCore
import SH1Assets
import simd

/// Contacts of shots, swings and cuts. Each method returns whether it hit an enemy.
extension WeaponController {
    /// Aims, moves the attack origin to the current hand and resolves the attack
    /// of this update. `raiseTrace` is the trace that ``advanceRaise(_:_:trace:enemies:)`` used.
    mutating func attack(
        _ step: CombatStep, _ player: inout TownPlayer, controls: Set<Control>, collision: TownCollision,
        raiseTrace: CombatTrace?, rig: CombatRig, enemies: inout CombatEnemyGroup, field: inout CombatField
    ) -> Bool {
        guard tracking else {
            rest(step, player, rig: rig)
            return false
        }

        let trace = raiseTrace ?? CombatTrace(enemies: enemies.enemies, collision: collision)
        // The original passes the last stored attack position to the gun trace.
        let origin = aim.origin ?? grip(player, rig: rig, reach: nil).hand
        let wasTurning = action.turn != nil
        followTarget(
            step, &player, origin: origin, controls: controls, isRaising: raiseTrace != nil,
            trace: trace, enemies: enemies)
        let beamYaw = alignTorso(step, &player, origin: origin, wasTurning: wasTurning, trace: trace)

        let grip = grip(player, rig: rig, reach: strike?.range.upperBound)
        let hand = weapon.isMelee ? grip.hand : GunRay.joint(grip.hand)
        // Preserve the actual sample at the last player poll. Intermediate
        // locomotion and presentation ticks must not move the ray origin.
        if action.turn == nil || action.isEntering || step.control > 0 { aim.origin = hand }
        if weapon == .blaster, track?.showsBeam == true {
            // Player_CombatUpdate 7958–7991. Practice uses the regular
            // map's beam callback even on the otherwise empty opening.
            field.effects.beam = BlasterBeam(
                muzzle: grip.tip, player: player.position, yaw: beamYaw,
                pitch: aim.pitch, color: rules.blasterColor, trace: trace)
        }
        if let gasAttack {
            return cut(
                step, gasAttack, grip: grip, player: player, trace: trace, enemies: &enemies, field: &field)
        }
        if field.effects.flash != nil { field.effects.follow(grip.tip) }
        guard !action.hasFired else { return false }

        if phase == .firing {
            let shot = Shot(origin: origin, hand: hand, muzzle: grip.tip, beamYaw: beamYaw)
            return shoot(shot, player: player, trace: trace, enemies: &enemies, field: &field)
        }
        guard let strike else {
            slash = WeaponSlash()
            return false
        }

        return strike.isSlash
            ? cut(step, strike, grip: grip, player: player, trace: trace, enemies: &enemies, field: &field)
            : swing(strike, grip: grip, player: player, trace: trace, enemies: &enemies, field: &field)
    }

    // MARK: - Blunt strikes

    /// The pipe and the hammer. The window ends at the time that the animation has reached, and the
    /// first contact ends the attack.
    private mutating func swing(
        _ strike: MeleeSweep.Attack, grip: CombatRig.Grip, player: TownPlayer, trace: CombatTrace,
        enemies: inout CombatEnemyGroup, field: inout CombatField
    ) -> Bool {
        guard action.requestedAttack, let track, !track.linking,
            let hit = action.sweep.advance(
                strike, offset: track.key - track.start, player: player.position, hand: grip.hand, tip: grip.tip,
                trace: trace)
        else { return false }

        land(hit, of: strike, heading: player.yaw, trace: trace, enemies: &enemies, field: &field)
        return true
    }

    /// Applies the contacts of a blunt strike, a kick or a stomp.
    mutating func land(
        _ hit: MeleeSweep.Impact, of strike: MeleeSweep.Attack, heading: Float, trace: CombatTrace,
        enemies: inout CombatEnemyGroup, field: inout CombatField
    ) {
        let finishes = strike == .kick || strike == .stomp
        for contact in hit.contacts {
            let slot = contact.index
            guard let body = trace.bodies[slot] else { continue }

            field.play(finishes ? .cue(.finish) : .impact(weapon), at: contact.point, volume: 192)
            let multiplier = enemies[slot].hasDetectedPlayer ? 1 : 4
            let amount = finishes && trace.flagged.contains(slot) ? 1000 : strike.damage
            enemies.take(
                EnemyDamage(
                    amountQ12: field.random.damageQ12(amount) * multiplier, attack: strike.rawValue,
                    heading: heading, impulse: hit.impulse),
                in: slot)
            field.bleed(
                at: contact.point, size: strike.bloodSize, owner: slot, blood: enemies[slot].blood,
                anchor: body.center, on: trace.collision)
        }
    }

    /// Player_CombatUpdate 7787–7813 stores the right foot below
    /// Aim and the right hand while reloading. The next lock
    /// search reads this coordinate before updating the bones.
    private mutating func rest(_ step: CombatStep, _ player: TownPlayer, rig: CombatRig) {
        aim.target = nil
        if phase == .reload {
            aim.origin = rig.grip(player, weapon, torsoPose, 0, 0, nil).hand
        } else {
            aim.origin = rig.restingFoot(player, weapon)
        }
        if phase == .lowering { aim.flex.lower(delta: step.control) } else { aim.flex = PlayerFlex() }
    }

    private func grip(_ player: TownPlayer, rig: CombatRig, reach: Int?) -> CombatRig.Grip {
        rig.grip(player, weapon, torsoPose, aim.flex.pitchAngle, aim.flex.yawAngle, reach)
    }

    // MARK: - Shots

    private struct Shot {
        /// The attack position stored by the previous update.
        let origin: SIMD3<Float>
        let hand, muzzle: SIMD3<Float>
        let beamYaw: Int
    }

    private func ray(of shot: Shot, yaw: Float, trace: CombatTrace, field: CombatField) -> GunRay {
        if weapon == .blaster && rules.aim.extraAutoAiming && field.effects.beam != nil {
            return GunRay(origin: shot.origin, yaw: shot.beamYaw, pitch: aim.pitch)
        }
        let lock = aim.target.map { AimLock(index: $0, pitch: aim.pitch) }
        return trace.gunRay(from: shot.origin, hand: shot.hand, yaw: yaw, lock: lock, rules: rules.aim)
    }

    private mutating func shoot(
        _ shot: Shot, player: TownPlayer, trace: CombatTrace,
        enemies: inout CombatEnemyGroup, field: inout CombatField
    ) -> Bool {
        action.hasFired = true
        guard let gun = weapon.gun, ammunition.fire(weapon) else {
            field.play(.empty(weapon), volume: 128)
            field.noise = 32
            return false
        }

        field.play(.attack(weapon), volume: weapon == .blaster ? 48 : 128)
        field.noise = 200
        let ray = ray(of: shot, yaw: player.yaw, trace: trace, field: field)
        if weapon != .blaster {
            field.effects.shoot(
                at: shot.muzzle, yaw: ray.yaw, pitch: min(1664, max(384, aim.pitch)),
                weapon: weapon, random: &field.random)
        }

        let victim = aim.target.map {
            ShotTarget(from: player.position, to: enemies[$0].position, fallen: trace.flagged.contains($0))
        }
        let camera = field.listener.camera
        var misses = [SIMD3<Float>]()
        let hits = field.random.fire(
            weapon: weapon, ray: ray, aimTime: aim.time, target: victim, trace: trace,
            dark: rules.aim.dark, blaster: rules.blasterColor
        ) { slot, point, stream in
            field.effects.hit(
                at: point, size: gun.bloodSize, owner: slot, blood: enemies[slot].blood,
                anchor: trace.bodies[slot]?.center ?? point,
                camera: camera, surface: trace.collision.bloodSurface, random: &stream)
        } onMiss: { delta in
            misses.append(delta)
        }
        // The laser carries no bullet that could chip a wall.
        if weapon != .blaster {
            for delta in misses { field.strayShots.add(delta, from: ray.origin, weapon: weapon) }
        }

        // Combat_HitApply accumulates every pellet before the enemy
        // update consumes damage once. Only the rifle imparts momentum.
        var totals = DamageTotals(slots: enemies.enemies.count)
        for hit in hits {
            if weapon != .blaster && totals.amounts[hit.index] == 0 {
                field.play(.impact(weapon), at: hit.point, volume: 192)
            }
            totals.add(hit.damage, impulse: hit.impulse, to: hit.index)
        }
        for slot in totals.amounts.indices where totals.amounts[slot] > 0 {
            enemies.take(totals.damage(to: slot, attack: weapon.shotID, heading: player.yaw), in: slot)
        }
        return !hits.isEmpty
    }

    // MARK: - Slashes

    /// The knife, the katana, the axe and the gas tools.
    private mutating func cut(
        _ step: CombatStep, _ attack: MeleeSweep.Attack, grip: CombatRig.Grip, player: TownPlayer,
        trace: CombatTrace, enemies: inout CombatEnemyGroup, field: inout CombatField
    ) -> Bool {
        guard let track, !track.linking, phase != .raising else {
            if phase == .followThrough && !attack.isMotorized { slash.link() } else { slash = WeaponSlash() }
            return false
        }

        if step.control > 0 {
            slash.bled = 0
            slash.surprised = 0
        }
        // The running motor starts the next attack as soon as one ends.
        if attack.isMotorized && gas.powered && slash.isOver { slash.request() }
        let struck = slash.flags | slash.carried
        guard
            let result = slash.advance(
                attack, powered: gas.cutting, time: track.time - track.start * 4096,
                player: player.position, hand: grip.hand, tip: grip.tip, trace: trace),
            !result.hits.isEmpty
        else { return false }

        return apply(
            result, of: attack, struck: struck, heading: player.yaw, trace: trace, enemies: &enemies, field: &field)
    }

    /// Dispatches in substep then NPC slot order. Effect allocation
    /// consumes random draws between hits. Each NPC reads the sum once.
    private mutating func apply(
        _ result: WeaponSlash.Result, of attack: MeleeSweep.Attack, struck: Int, heading: Float,
        trace: CombatTrace, enemies: inout CombatEnemyGroup, field: inout CombatField
    ) -> Bool {
        var struck = struck
        var totals = DamageTotals(slots: enemies.enemies.count)
        let bled = slash.bled
        for hit in result.hits {
            for contact in hit.contacts {
                let slot = contact.index
                guard let body = trace.bodies[slot] else { continue }

                if gas.cutting {
                    gas.touch()
                } else if struck & (1 << slot) == 0 {
                    field.play(
                        attack.isMotorized ? .cue(.finish) : .impact(weapon), at: contact.point, volume: 192)
                }
                struck |= 1 << slot

                if !enemies[slot].hasDetectedPlayer { slash.surprised |= 1 << slot }
                let amount = result.roll(aware: slash.surprised & (1 << slot) == 0, random: &field.random)
                totals.add(amount, impulse: hit.impulse, to: slot)
                if amount != 0 || result.shock != 0, bled & (1 << slot) == 0 {
                    slash.bled |= 1 << slot
                    field.bleed(
                        at: contact.point, size: attack.bloodSize, owner: slot, blood: enemies[slot].blood,
                        anchor: body.center, on: trace.collision)
                }
            }
        }

        var lands = false
        for slot in totals.amounts.indices where totals.amounts[slot] != 0 || totals.impulses[slot] != .zero {
            enemies.take(totals.damage(to: slot, attack: attack.rawValue, heading: heading), in: slot)
            lands = true
        }

        return lands
    }
}

/// Per-slot sums of the contacts of one attack.
private struct DamageTotals {
    private(set) var amounts: [Int]
    private(set) var impulses: [SIMD3<Float>]

    init(slots: Int) {
        amounts = Array(repeating: 0, count: slots)
        impulses = Array(repeating: .zero, count: slots)
    }

    mutating func add(_ amount: Int, impulse: SIMD3<Float>, to slot: Int) {
        amounts[slot] += amount
        impulses[slot] += impulse
    }

    func damage(to slot: Int, attack: Int, heading: Float) -> EnemyDamage {
        EnemyDamage(amountQ12: amounts[slot], attack: attack, heading: heading, impulse: impulses[slot])
    }
}
