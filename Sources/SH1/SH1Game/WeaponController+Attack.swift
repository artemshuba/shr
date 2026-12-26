import SHCore
import SH1Assets
import simd

/// Contacts of shots, swings and cuts.
extension WeaponController {
    /// Metres. A shot at an enemy no farther than this is one at short range.
    private static let closeRange: Float = 2

    /// What a turn to the target leaves for the attack of the same update.
    struct Sight {
        let trace: CombatTrace
        /// The last stored attack position, which the original passes to the gun trace.
        let origin: SIMD3<Float>
        let wasTurning: Bool
    }

    /// Player_UpperBodyMainUpdate turns Harry to his target before he moves. `raiseTrace` is the trace that
    /// ``advanceRaise(_:_:trace:enemies:)`` used. Returns nothing while no weapon is up.
    mutating func turnToTarget(
        _ step: CombatStep, _ player: inout TownPlayer, controls: Set<Control>, collision: TownCollision,
        raiseTrace: CombatTrace?, rig: CombatRig, enemies: CombatEnemyGroup
    ) -> Sight? {
        guard tracking else { return nil }

        let trace = raiseTrace ?? CombatTrace(enemies: enemies.enemies, collision: collision)
        let origin = aim.origin ?? grip(player, rig: rig, reach: nil).hand
        let wasTurning = action.turn != nil
        followTarget(
            step, &player, origin: origin, controls: controls, isRaising: raiseTrace != nil,
            trace: trace, enemies: enemies)
        swingTowardsTarget(step, &player, origin: origin, trace: trace)

        return Sight(trace: trace, origin: origin, wasTurning: wasTurning)
    }

    /// Player_CombatUpdate. Aims, moves the attack origin to the current hand and resolves the attack of this update.
    mutating func attack(
        _ step: CombatStep, _ player: TownPlayer, sight: Sight?, rig: CombatRig,
        enemies: inout CombatEnemyGroup, field: inout CombatField
    ) {
        guard let sight else {
            rest(step, player, rig: rig)
            return
        }

        let trace = sight.trace, origin = sight.origin
        let beamYaw = alignTorso(step, player, origin: origin, wasTurning: sight.wasTurning, trace: trace)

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
        if let slashAttack {
            cut(
                step, slashAttack, grip: grip, player: player, trace: trace, enemies: &enemies, field: &field)
            return
        }

        field.effects.follow(grip.tip)
        guard !action.hasFired else {
            closeShot(player: player, enemies: enemies, field: &field)
            return
        }

        if phase == .firing {
            let shot = Shot(origin: origin, hand: hand, muzzle: grip.tip, beamYaw: beamYaw)
            shoot(shot, player: player, trace: trace, enemies: &enemies, field: &field)
        } else if let strike, action.hasSwung, let track, !track.linking,
            let hit = action.sweep.advance(
                strike, offset: track.key - track.start, player: player.position, hand: grip.hand, tip: grip.tip,
                trace: trace)
        {
            land(hit, of: strike, heading: player.yaw, trace: trace, enemies: &enemies, field: &field)
        }
    }

    /// Applies the contacts of a swing, a kick or a stomp.
    mutating func land(
        _ hit: MeleeSweep.Impact, of strike: MeleeSweep.Attack, heading: Float, trace: CombatTrace,
        enemies: inout CombatEnemyGroup, field: inout CombatField
    ) {
        let finishes = strike == .kick || strike == .stomp
        for contact in hit.contacts {
            let slot = contact.index
            guard let body = trace.bodies[slot] else { continue }

            field.shakes.append(Vibration.Request(script: .strike))
            field.hit(enemies[slot], with: finishes ? .cue(.finish) : .impact(weapon), at: contact.point)
            let multiplier = enemies[slot].hasDetectedPlayer ? 1 : 4
            let amount = finishes && trace.flagged.contains(slot) ? 1000 : strike.damage
            enemies.take(
                EnemyDamage(
                    amountQ12: field.random.damageQ12(amount) * multiplier, attack: strike.rawValue,
                    heading: heading, impulse: hit.impulse),
                in: slot)
            field.bleed(
                at: contact.point, size: enemies[slot].bloodSize(ofHit: strike.bloodSize, from: weapon), owner: slot,
                blood: enemies[slot].blood,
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
    ) {
        action.hasFired = true
        guard let gun = weapon.gun, ammunition.fire(weapon) else {
            field.play(.empty(weapon), volume: 128)
            field.noise = 32
            return
        }

        action.isShotOpen = true
        field.play(.attack(weapon), volume: weapon == .blaster ? 48 : 128)
        field.noise = 200
        // Each pellet shakes the controller, whatever it hits.
        for _ in 0..<gun.pellets { field.shakes.append(Vibration.Request(script: .gunshot)) }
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
                at: point, size: enemies[slot].bloodSize(ofHit: gun.bloodSize, from: weapon), owner: slot,
                blood: enemies[slot].blood,
                anchor: trace.bodies[slot]?.center ?? point,
                bullet: Wounds.Bullet(weapon: weapon, way: simd_normalize(point - ray.origin)), camera: camera,
                surface: trace.collision.bloodSurface, random: &stream)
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
            if totals.amounts[hit.index] == 0 {
                field.hit(enemies[hit.index], with: weapon == .blaster ? nil : .impact(weapon), at: hit.point)
            }
            totals.add(hit.damage, impulse: hit.impulse, to: hit.index)
        }
        for slot in totals.amounts.indices where totals.amounts[slot] > 0 {
            enemies.take(totals.damage(to: slot, attack: weapon.shotID, heading: player.yaw), in: slot)
        }
    }

    /// The end of Combat_AttackUpdate, where a shot counts for the results of the game. One that something has cut short
    /// does not.
    private mutating func closeShot(player: TownPlayer, enemies: CombatEnemyGroup, field: inout CombatField) {
        guard action.isShotOpen, let gun = weapon.gun, let track, !track.linking,
            track.finished || track.key - weapon.shotKey >= gun.window
        else { return }

        action.isShotOpen = false
        field.count.add(kind(of: gun, player: player, enemies: enemies))
    }

    private func kind(of gun: GunAttack, player: TownPlayer, enemies: CombatEnemyGroup) -> FightCount.Attack {
        switch weapon {
        case .blaster: return .blaster
        case .handgun, .rifle: break
        default: return .blindShot
        }
        guard let target = aim.target else { return .blindShot }
        guard !rules.aim.dark else { return .darkShot }

        let distance = simd_distance(player.position, enemies[target].position)
        return distance > Float(gun.range) / 3 ? .longShot : distance > Self.closeRange ? .middleShot : .closeShot
    }

    // MARK: - Slashes

    /// The knife, the axe, the katana and the gas tools.
    private mutating func cut(
        _ step: CombatStep, _ attack: MeleeSweep.Attack, grip: CombatRig.Grip, player: TownPlayer,
        trace: CombatTrace, enemies: inout CombatEnemyGroup, field: inout CombatField
    ) {
        guard let track, !track.linking, phase != .raising else {
            if phase == .followThrough && slash.isActive && !weapon.isGasPowered {
                slash.carry()
            } else {
                slash = WeaponSlash()
            }
            return
        }

        // A running motor asks for the next attack as soon as one ends.
        if gas.powered && !slash.isActive { slash.request() }
        guard slash.isActive else {
            slash = WeaponSlash()
            return
        }

        if step.control > 0 { slash.bled = 0 }
        var struck = slash.flags
        let result = slash.advance(
            attack, powered: gas.cutting, time: track.time - track.start * 4096, isPoll: step.control > 0,
            player: player.position, hand: grip.hand, tip: grip.tip, trace: trace)
        // The end of Combat_AttackUpdate. The knife and the axe do not count for the results of the game.
        if !slash.isActive, weapon.isGasPowered || weapon == .katana { field.count.add(.specialBlade) }
        guard let result, !result.hits.isEmpty else { return }

        // Dispatch in substep then NPC slot order. Effect allocation
        // consumes random draws between hits.
        var totals = DamageTotals(slots: enemies.enemies.count)
        let bled = slash.bled
        for hit in result.hits {
            for contact in hit.contacts {
                let slot = contact.index
                guard let body = trace.bodies[slot] else { continue }

                let isFirst = struck & (1 << slot) == 0
                if isFirst { field.shakes.append(Vibration.Request(script: .slash)) }
                if gas.cutting && !(isFirst && enemies[slot].hitCue != nil) {
                    gas.touch()
                } else if isFirst {
                    field.hit(
                        enemies[slot], with: weapon.isGasPowered ? .cue(.finish) : .impact(weapon), at: contact.point)
                }
                struck |= 1 << slot
                let amount = result.roll(aware: enemies[slot].hasDetectedPlayer, random: &field.random)
                totals.add(amount, impulse: hit.impulse, to: slot)
                if amount != 0 || result.shock != 0, bled & (1 << slot) == 0 {
                    slash.bled |= 1 << slot
                    field.bleed(
                        at: contact.point, size: enemies[slot].bloodSize(ofHit: attack.bloodSize, from: weapon),
                        owner: slot, blood: enemies[slot].blood,
                        anchor: body.center, on: trace.collision)
                }
            }
        }

        for slot in totals.amounts.indices where totals.amounts[slot] != 0 || totals.impulses[slot] != .zero {
            enemies.cut(totals.damage(to: slot, attack: attack.rawValue, heading: player.yaw), in: slot)
        }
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
