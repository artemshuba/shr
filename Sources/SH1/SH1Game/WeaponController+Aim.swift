import SHCore
import SH1Assets
import simd

/// Target selection and the turns of Harry's body and torso.
extension WeaponController {
    /// Re-evaluate the incoming AimStartTargetLock before the weapon can
    /// consume the end key. No turn is due on the initial button press.
    mutating func advanceRaise(
        _ step: CombatStep, _ player: inout TownPlayer, trace: CombatTrace, enemies: CombatEnemyGroup
    ) {
        guard let origin = aim.origin else { return }

        updateLock(player, origin: origin, turn: 0, trace: trace, enemies: enemies)
        guard let target = aim.target, let body = trace.bodies[target] else {
            // The original starts the locked row before it looks for the target. Without a row the gun would stay
            // up and never be ready to fire.
            if track == nil { play(.locked, delta: 0) }
            enter(.aiming)
            return
        }

        // The turn towards the target takes the place of the one by the controls.
        let heading = GroanerMovement.units(player.yaw) - (player.motor?.steering ?? 0)
        var state = action.raise ?? AimSteering(body: heading, aim: heading)
        state.step(
            from: heading, to: GroanerMovement.units(player.direction(to: body).yaw),
            extra: rules.aim.extraAutoAiming,
            atEnd: track?.row == .locked && track?.finished == true, delta: step.control)
        action.raise = state
        if !rules.aim.extraAutoAiming && step.control > 0 { player.faceInCombat(state.body) }
    }

    /// Turns a held or requested lock before the torso follows it.
    mutating func followTarget(
        _ step: CombatStep, _ player: inout TownPlayer, origin: SIMD3<Float>, controls: Set<Control>,
        isRaising: Bool, trace: CombatTrace, enemies: CombatEnemyGroup
    ) {
        let turn = Int(controls.axis(.right, .left))
        if redirectTurn(player) { return }
        if action.turn != nil {
            advanceTurn(step, &player, origin: origin, turn: turn, trace: trace, enemies: enemies)
        } else if !isRaising || phase == .priming {
            updateLock(player, origin: origin, turn: turn, trace: trace, enemies: enemies)
        }
    }

    /// Player_CombatAnimUpdate 2927–2958. A swing turns Harry to the target that it finds again.
    mutating func swingTowardsTarget(
        _ step: CombatStep, _ player: inout TownPlayer, origin: SIMD3<Float>, trace: CombatTrace
    ) {
        guard phase.isSwing, !action.isEntering, !rules.aim.extraAutoAiming, step.control > 0,
            let target = aim.target, let body = trace.bodies[target],
            trace.lock(from: origin, yaw: player.yaw, previous: target, search: rules.aim.attack(weapon))?.index
                == target
        else { return }

        let bearing = GroanerMovement.units(player.direction(to: body).yaw) & 4095
        player.faceInCombat(
            AimSteering.pipe(body: GroanerMovement.units(player.yaw), target: bearing, delta: step.control))
    }

    /// Returns the Q12 yaw of the blaster's beam. `wasTurning` is the state before
    /// ``followTarget(_:_:origin:controls:isRaising:trace:enemies:)``.
    mutating func alignTorso(
        _ step: CombatStep, _ player: TownPlayer, origin: SIMD3<Float>, wasTurning: Bool, trace: CombatTrace
    ) -> Int {
        guard let target = aim.target, let body = trace.bodies[target] else {
            aim.flex.lower(delta: step.control)
            return GroanerMovement.units(player.yaw)
        }

        let bearing = GroanerMovement.units(player.direction(to: body).yaw) & 4095
        var beamYaw = GroanerMovement.units(player.yaw)
        let turn = action.turn
        let angle = turn.flatMap { $0.stage == .attack ? nil : $0.aim } ?? action.raise?.aim ?? bearing
        if weapon == .blaster {
            beamYaw = rules.aim.extraAutoAiming ? angle : AimOffset(from: origin, to: body.center).yaw
        }
        if phase != .raising || !action.isEntering {
            aim.flex.aim(
                weapon: weapon, phase: flexPhase(wasTurning: wasTurning), inclination: aim.pitch, direction: angle,
                body: GroanerMovement.units(player.yaw) & 4095, aligned: turn?.stage != .turning,
                delta: step.control)
        }
        return beamYaw
    }

    private func flexPhase(wasTurning: Bool) -> PlayerFlex.Phase {
        if let turn = action.turn {
            return switch turn.stage {
            case .turning: wasTurning ? .switching : .change
            case .locked: turn.ready ? .locked : .aligning
            default: .firing
            }
        }
        return switch phase {
        case .raising: .raising
        case .firing: .firing
        default: .locked
        }
    }

    // MARK: - Switching targets

    /// `reference` is the yaw towards the previous target, in radians.
    private mutating func beginTurn(_ player: TownPlayer, reference: Float?, throughAttack: Bool, key: Int? = nil) {
        if !throughAttack { aim.flex.changeTarget() }
        enter(.switching)
        action.turn = AimSwitch(
            body: GroanerMovement.units(player.yaw), aim: GroanerMovement.units(reference ?? player.yaw),
            weapon: weapon, throughAttack: throughAttack, key: key)
    }

    /// Another flick of the stick, or the death of the target, changes a turn that is under way.
    private mutating func redirectTurn(_ player: TownPlayer) -> Bool {
        guard let turn = action.turn, turn.stage == .turning || turn.stage == .locked,
            let slot = aim.focus?.slot, slot != aim.target
        else { return false }

        beginTurn(
            player, reference: Float(turn.aim) * .pi / 2048, throughAttack: turn.throughAttack, key: turn.key)
        aim.target = slot
        return true
    }

    private mutating func advanceTurn(
        _ step: CombatStep, _ player: inout TownPlayer, origin: SIMD3<Float>, turn: Int,
        trace: CombatTrace, enemies: CombatEnemyGroup
    ) {
        guard step.control > 0, var state = action.turn else { return }

        let bearing = aim.target.flatMap { trace.bodies[$0] }.map { body in
            GroanerMovement.units(player.direction(to: body).yaw)
        }
        let wasReady = state.ready, priorKey = state.key
        if aim.focus != nil { state.face(GroanerMovement.units(player.yaw)) }
        state.step(target: bearing, extra: rules.aim.extraAutoAiming, delta: step.control)
        action.turn = state
        track = state.track
        if !rules.aim.extraAutoAiming { player.faceInCombat(state.body) }

        switch state.stage {
        case .lost:
            aim.take(nil)
            input.trigger.consume()
            enter(.aiming)
        case .fire:
            firesDirectly = true
            fire(delta: step.control)
        case .locked where state.ready && priorKey == weapon.lockKey:
            // A held turn is polled in AimTargetLock on the following
            // update. CombatStateUpdate can accept fire on this one.
            if input.trigger.requested && rounds == 0 && ammunition.canReload(weapon) {
                enter(.reload)
            } else if input.trigger.requested {
                attackAfterTurn(player, origin: origin, bearing: state.aim, trace: trace)
            } else if wasReady {
                enter(.aiming)
                updateLock(player, origin: origin, turn: turn, trace: trace, enemies: enemies)
            }
        default: break
        }
    }

    /// The attack search can pick another enemy, which needs one more turn.
    private mutating func attackAfterTurn(
        _ player: TownPlayer, origin: SIMD3<Float>, bearing: Int, trace: CombatTrace
    ) {
        let lock =
            focusLock(from: origin, trace: trace)
            ?? trace.lock(from: origin, yaw: player.yaw, previous: aim.target, search: rules.aim.attack(weapon))
        input.trigger.consume()
        if let lock, lock.index != aim.target {
            beginTurn(player, reference: Float(bearing) * .pi / 2048, throughAttack: true)
            aim.take(lock)
        } else {
            if let lock { aim.pitch = lock.pitch }
            action.turn?.requestAttack()
        }
    }

    // MARK: - Locks

    private mutating func updateLock(
        _ player: TownPlayer, origin: SIMD3<Float>, turn: Int,
        trace: CombatTrace, enemies: CombatEnemyGroup
    ) {
        let previous = aim.target
        if let previous, trace.bodies[previous] == nil { aim.target = nil }

        if aim.focus != nil && !weapon.isMelee {
            followFocus(player, origin: origin, trace: trace)
        } else if let search = lockSearch(player, turn: turn, enemies: enemies) {
            let reference = aim.target.flatMap { trace.bodies[$0] }.map { player.direction(to: $0).yaw }
            let lock = trace.lock(
                from: origin, yaw: player.yaw, previous: aim.target, search: search, reference: reference)
            accept(lock, from: search, player: player, reference: reference)
        }

        aim.remember(player: player.position, enemy: aim.target.map { enemies[$0].position })
        if aim.target != previous { aim.time = 0 }
    }

    /// The lock comes from ``TargetFocus``, and the original phases decide when to take it.
    private mutating func followFocus(_ player: TownPlayer, origin: SIMD3<Float>, trace: CombatTrace) {
        let lock = focusLock(from: origin, trace: trace)
        switch phase {
        case .aiming where lock != nil && lock?.index != aim.target:
            let reference = aim.target.flatMap { trace.bodies[$0] }.map { player.direction(to: $0).yaw }
            beginTurn(player, reference: reference, throughAttack: false, key: upper.frame)
            aim.take(lock)
        case .priming where action.isEntering && lock != nil:
            accept(lock, from: rules.aim.attack(weapon), player: player, reference: player.yaw)
        case .raising where !action.isEntering && aim.target == nil:
            // The free raise plays another row. The lock follows once the weapon is up.
            break
        case .aiming, .raising, .priming:
            aim.take(lock)
        default:
            if lock?.index == aim.target { aim.levelPitch(lock) }
        }
    }

    private func focusLock(from origin: SIMD3<Float>, trace: CombatTrace) -> AimLock? {
        guard let slot = aim.focus?.slot, let body = trace.bodies[slot] else { return nil }

        return AimLock(index: slot, pitch: AimOffset(from: origin, to: body.center).pitch)
    }

    /// The search that this phase performs, if any.
    private func lockSearch(_ player: TownPlayer, turn: Int, enemies: CombatEnemyGroup) -> AimRules.Search? {
        if action.isEntering && (phase == .priming || phase.isSwing) { return rules.aim.attack(weapon) }
        if phase == .aiming && !weapon.isMelee && turn != 0 && aim.target != nil { return rules.aim.change(turn) }
        if phase == .raising && !weapon.isMelee {
            return action.isEntering || aim.target != nil ? rules.aim.raise : nil
        }
        if phase == .aiming, let target = aim.target,
            aim.hasMoved(player: player.position, enemy: enemies[target].position)
        {
            return rules.aim.moved
        }
        return nil
    }

    private mutating func accept(
        _ lock: AimLock?, from search: AimRules.Search, player: TownPlayer, reference: Float?
    ) {
        switch search {
        case .side:
            if lock != nil { beginTurn(player, reference: reference, throughAttack: false, key: upper.frame) }
            aim.target = lock?.index
        case .nearest where phase == .priming && lock != nil && lock?.index != aim.target:
            // PlayerFlag_Unk9 carries an attack through the switch.
            // Neither a round nor an attack sound is due on this tick.
            beginTurn(player, reference: reference, throughAttack: true, key: attackEntryKey)
            aim.target = lock?.index
        case .nearest where phase == .priming:
            firesDirectly = lock != nil || firesDirectly
            aim.target = lock?.index
        case .cone where phase == .aiming:
            // A moved lock can be lost, but cannot jump to another slot.
            if lock?.index != aim.target { aim.target = nil }
        default:
            aim.target = lock?.index
        }
        aim.levelPitch(lock)
    }
}

private extension TownPlayer {
    func direction(to body: BodyVolume) -> SIMD2<Float> {
        SIMD2(body.center.x, body.center.z) - groundPosition
    }
}
