import Foundation
import SHCore
import SH1Assets
import simd

package enum CombatKey: Sendable {
    case select(Weapon), aim, attack, reload
}

package struct CombatStatus: Equatable, Sendable {
    package let weapon: Weapon
    package let rounds, reserve: Int?
    package let unlimited: Bool
    package let hp, enemies: Int
    package let reloading, hit, hurt: Bool
}

/// Isolated practice encounter. The story dispatcher has no rows in this mode.
package struct CombatScene: Sendable {
    enum Phase {
        case lowered, raising, extending, aiming, switching, priming, lowering, firing, swing, followThrough, heavy, reload

        var strike: PipeSwing.Attack? {
            switch self {
            case .swing: .light
            case .followThrough: .chained
            case .heavy: .heavy
            default: nil
            }
        }
    }
    package private(set) var sounds: [CombatSound] = []
    private var listener = CameraPose(position: .zero, yaw: 0, pitch: 0)
    private var listenerPlayer = SIMD3<Float>.zero

    mutating func clearSounds() { sounds.removeAll(keepingCapacity: true) }

    private mutating func play(_ sample: CombatSound.Sample, at point: SIMD3<Float>, volume: Int, pitch: Int? = nil) {
        sounds.append(CombatSound(sample, at: point, volume: volume, pitch: pitch, player: listenerPlayer, camera: listener))
    }

    private var audioRandom = ShotSpread()
    package private(set) var effects = CombatEffects()
    private let rig: CombatRig
    private var spread = ShotSpread()
    private var behavior = ShotSpread()
    private(set) var target: Int?
    private var switching: AimSwitch?
    private var attackEntryKey = 592
    private var flexTicks = 0.0
    private var initialPitch: Float = 0
    package private(set) var twist: Float = 0
    var aimRules = AimRules()
    private var targetPitch = 1024
    private var lastPlayerPosition: SIMD3<Float>?
    private var lastEnemyPosition: SIMD3<Float>?
    private var action: CombatClip?
    private var actionTicks = 0.0
    private var finisher: Int?
    package var fullBody: PoseSample? { reacting ? injury.animation?.pose : action?.pose(actionTicks) }
    package var reacting: Bool { injury.reacting }
    package private(set) var damageFrom: PoseSample?
    package private(set) var damageUpper: PoseSample?
    package var damageBlend: Float { Float(injury.animation?.blend ?? 4096) / 4096 }
    private var aimTicks = 0.0
    private var previousHand: SIMD3<Float>?
    private var pipeSwing = PipeSwing()
    private var previousFoot: MeleeLine?
    package private(set) var dogs: [Groaner]
    package private(set) var weapon = Weapon.handgun
    package private(set) var pitch: Float = 0
    private(set) var phase = Phase.lowered
    var injury = PlayerInjury()
    var hp: Int { injury.hp }
    private var presentationTime = 0.0
    var ammunition = CombatAmmunition()
    private var ticks = 0.0
    private var awake = false
    private(set) var noise: UInt8 = 0
    private var stepRandom = ShotSpread()
    private var aim = false
    private var trigger = CombatTrigger()
    private var chain = false
    private var reload = false
    private var gunFired = false
    private var dryFire = false
    private var reloadSoundPlayed = false
    private var hitTicks = 0
    private var hurtTicks = 0
    private var selection: Weapon?
    private var rounds: Int { ammunition[weapon].loaded }

    init(collision: TownCollision, rig: CombatRig, spawns: [SIMD2<Float>] = [[-5.5,-146], [-8,-143]],
         stats: GroanerStats? = nil) {
        self.rig = rig
        var random = ShotSpread()
        dogs = spawns.map { Groaner($0, collision: collision, stats: stats ?? GroanerStats(random: &random)) }
        behavior = random
    }

    package var status: CombatStatus {
        CombatStatus(weapon: weapon, rounds: weapon == .pipe ? nil : rounds,
                     reserve: weapon == .pipe || ammunition.unlimited ? nil : ammunition[weapon].reserve,
                     unlimited: ammunition.unlimited, hp: hp,
                     enemies: dogs.filter { $0.hp > 0 }.count,
                     reloading: phase == .reload, hit: hitTicks > 0, hurt: hurtTicks > 0)
    }

    private var clip: CombatClip {
        let pistol = weapon == .handgun
        switch phase {
        case .lowered: return CombatClip(568...568, 1)
        case .raising:
            if weapon == .pipe { return CombatClip(568...579, 45) }
            return CombatClip(570...579, pistol ? 35 : 40)
        case .extending, .switching, .priming: return CombatClip(582...592, pistol ? 40 : 30)
        case .aiming: return weapon == .pipe ? CombatClip(579...579, 1) : CombatClip(592...592, 1)
        case .lowering:
            if weapon == .pipe { return CombatClip(568...579, 40) }
            return CombatClip(570...592, pistol ? 30 : 20)
        case .firing: return CombatClip(dryFire ? 601...604 : 594...604, pistol ? 25 : 22)
        case .reload: return pistol ? CombatClip(605...658, 30) : CombatClip(605...641, 17)
        case .swing: return CombatClip(637...659, 20)
        case .followThrough: return CombatClip(614...634, 16)
        case .heavy: return CombatClip(584...613, 25)
        }
    }

    // Walk, run, step, turn and idle share the lower animation clock until aim starts.
    package var overlay: PoseSample? { phase == .lowered ? nil : upper }

    package var upper: PoseSample {
        if let key = switching?.key { return PoseSample(frame: key, next: key, fraction: 0) }
        let pose = clip.pose(ticks)
        guard phase == .lowering else { return pose }
        let sum = clip.keys.lowerBound + clip.keys.upperBound
        return PoseSample(frame: sum - pose.frame, next: sum - pose.next, fraction: pose.fraction)
    }
    package var fall: PoseSample? { injury.dead ? injury.animation?.pose : nil }

    mutating func key(_ key: CombatKey, down: Bool) {
        switch key {
        case .select(let value):
            if down && !reacting { selection = value }
        case .aim: aim = down
        case .attack:
            trigger.set(down, queue: !reacting && action == nil && phase != .swing && phase != .reload)
        case .reload:
            if down && !reacting { reload = true }
        }
    }

    mutating func stop() {
        if switching != nil { enter(.lowering) }
        aim = false
        trigger = CombatTrigger()
        reload = false
        chain = false
        selection = nil
    }

    private mutating func enter(_ next: Phase) {
        phase = next
        switching = nil
        // The empty trigger requests a reload only. A shot after the
        // transfer requires a held button or a new press.
        if next == .reload { trigger.consume() }
        chain = false
        ticks = 0
        gunFired = false
        dryFire = false
        reloadSoundPlayed = false
        pipeSwing = PipeSwing()
        previousFoot = nil
        if next != .firing && next != .priming { aimTicks = 0 }
    }

    private mutating func updateWeapon(_ step: CombatStep) {
        // SteelPipe tap accepts a second press during keys 642...647.
        // Transfer at 648, resetting the hit latch for the second arc.
        if phase == .swing && trigger.pulse != nil && (642..<648).contains(upper.frame) { chain = true }
        // Upper-body control reads the previous key before animation.
        // Check for crossing rather than equality at the sound threshold.
        let reloadComplete = phase == .reload && upper.frame == clip.keys.upperBound
        if phase == .reload && !reloadSoundPlayed && upper.frame >= (weapon == .handgun ? 642 : 628) {
            play(.reload(weapon), at: listenerPlayer, volume: 128)
            noise = 32
            reloadSoundPlayed = true
        }
        let before = ticks
        ticks += step.frames
        if phase == .swing && chain && upper.frame >= 648 {
            enter(.followThrough)
            return
        }
        if let strike = phase.strike, before < clip.tick(atOffset: strike.window.lowerBound),
           ticks >= clip.tick(atOffset: strike.window.lowerBound) {
            noise = 64
            play(.attack(weapon), at: listenerPlayer, volume: 128)
        }
        let entryKey = phase == .firing ? 604 : (phase == .reload ? 588 : 592)
        switch phase {
        case .switching, .priming: return
        case .lowered, .aiming: break
        case .reload:
            guard reloadComplete else { return }
            ammunition.refill(weapon)
            target = nil
            enter(.aiming)
        case .lowering:
            guard ticks >= clip.duration || trigger.requested || aim || reload || selection != nil else { return }
            enter(.lowered)
        default:
            guard ticks >= clip.duration else { return }
            if phase == .raising && weapon != .pipe { enter(.extending); return }
            enter(.aiming)
        }

        if let selection {
            self.selection = nil
            if weapon != selection {
                weapon = selection
                reload = false
                enter(.lowered)
            }
        }
        let wantsAttack = trigger.requested
        // R is an arena shortcut. Automatic reload requires that the
        // weapon is already raised. Raising itself fills without a cue.
        if (reload || (phase == .aiming && wantsAttack && rounds == 0)) && ammunition.canReload(weapon) {
            reload = false
            enter(.reload)
            return
        }
        reload = false
        if !aim && !wantsAttack {
            if phase != .lowered { enter(.lowering) }
        } else if phase == .lowered {
            ammunition.refill(weapon)
            enter(.raising)
        } else if wantsAttack {
            if weapon == .pipe {
                guard let choice = trigger.choice else { return }
                trigger.consume()
                enter(choice == .hold ? .heavy : .swing)
            } else {
                trigger.consume()
                attackEntryKey = entryKey
                enter(.priming)
            }
        }
    }

    private mutating func beginSwitch(_ player: TownPlayer, reference: Float?, throughAttack: Bool, key: Int = 592) {
        let start = Int((player.yaw * 2048 / .pi).rounded())
        let bearing = Int(((reference ?? player.yaw) * 2048 / .pi).rounded())
        enter(.switching)
        switching = AimSwitch(body: start, aim: bearing, weapon: weapon, throughAttack: throughAttack, key: key)
    }

    private mutating func advanceSwitch(_ step: CombatStep, _ player: inout TownPlayer, origin: SIMD3<Float>,
                                        turn: Int, trace: CombatTrace) {
        guard step.control > 0, var state = switching else { return }
        let bearing = target.flatMap { trace.bodies[$0] }.map {
            let direction = SIMD2($0.center.x, $0.center.z) - player.groundPosition
            return Int((direction.yaw * 2048 / .pi).rounded())
        }
        let wasReady = state.ready
        let priorKey = state.key
        state.step(target: bearing, extra: aimRules.extraAutoAiming, delta: step.control)
        switching = state
        if !aimRules.extraAutoAiming {
            player.aim(at: .forward(Float(state.body) * .pi / 2048), limit: .pi)
        }
        switch state.stage {
        case .lost:
            target = nil
            targetPitch = 1024
            trigger.consume()
            enter(.aiming)
        case .fire:
            enter(.firing)
            // The request reads 594 before Anim_PlayOnce advances the
            // hand by one controller update on the same tick.
            ticks = Double(step.control * 120) / 4096
        case .locked where state.ready && priorKey == 592:
            // A held turn is polled in AimTargetLock on the following
            // update. CombatStateUpdate can accept fire on this one.
            if trigger.requested && rounds == 0 && ammunition.canReload(weapon) {
                enter(.reload)
            } else if trigger.requested {
                let lock = trace.lock(from: origin, yaw: player.yaw, previous: target,
                                      search: aimRules.attack(weapon))
                trigger.consume()
                if let lock, lock.index != target {
                    beginSwitch(player, reference: Float(state.aim) * .pi / 2048, throughAttack: true)
                    target = lock.index
                    targetPitch = lock.pitch
                } else {
                    if let lock { targetPitch = lock.pitch }
                    switching?.requestAttack()
                }
            } else if wasReady {
                enter(.aiming)
                updateLock(player, origin: origin, turn: turn, trace: trace)
            }
        default: break
        }
    }

    private mutating func updateLock(_ player: TownPlayer, origin: SIMD3<Float>,
                                     turn: Int, trace: CombatTrace) {
        let oldTarget = target
        if let target, trace.bodies[target] == nil {
            self.target = nil
        }
        let startsAttack = ticks == 0 && (phase == .priming || phase.strike != nil)
        let search: AimRules.Search?
        if startsAttack {
            search = aimRules.attack(weapon)
        } else if phase == .aiming && weapon != .pipe && turn != 0 && target != nil {
            search = aimRules.change(turn)
        } else if weapon != .pipe && (phase == .raising || phase == .extending) {
            let firstRaise = ticks == 0 && phase == .raising
            search = firstRaise || target != nil ? aimRules.raise : nil
        } else if phase == .aiming, let target,
                  lastPlayerPosition != player.position || lastEnemyPosition != dogs[target].position {
            search = aimRules.moved
        } else {
            search = nil
        }
        if let search {
            let reference = target.flatMap { trace.bodies[$0] }.map {
                (SIMD2($0.center.x, $0.center.z) - player.groundPosition).yaw
            }
            let lock = trace.lock(from: origin, yaw: player.yaw, previous: target,
                                  search: search, reference: reference)
            switch search {
            case .side:
                if lock != nil { beginSwitch(player, reference: reference, throughAttack: false) }
                target = lock?.index
            case .nearest where phase == .priming && lock != nil && lock?.index != target:
                // PlayerFlag_Unk9 carries an attack through the switch.
                // Neither a round nor an attack sound is due on this tick.
                beginSwitch(player, reference: reference, throughAttack: true, key: attackEntryKey)
                target = lock?.index
            case .nearest where phase == .priming:
                // The same Unk30 blend and active-key gate apply when
                // firing without a target or at an existing lock.
                let start = Int((player.yaw * 2048 / .pi).rounded())
                switching = AimSwitch(body: start, aim: start, weapon: weapon, throughAttack: true, key: attackEntryKey)
                switching?.requestAttack()
                target = lock?.index
            case .cone where phase == .aiming:
                // A moved lock can be lost, but cannot jump to another slot.
                if lock?.index != target { target = nil }
            default:
                target = lock?.index
            }
            targetPitch = lock?.pitch ?? 1024
        }
        lastPlayerPosition = player.position
        lastEnemyPosition = target.map { dogs[$0].position }
        if target != oldTarget {
            aimTicks = 0
            initialPitch = pitch
            flexTicks = 0
        }
    }

    private mutating func targeting(_ step: CombatStep, _ player: inout TownPlayer, controls: Set<Control>, collision: TownCollision) {
        let aiming = phase != .lowered && phase != .lowering && phase != .reload
        guard aiming else {
            target = nil
            previousHand = nil
            pitch = 0
            twist = 0
            flexTicks = 0
            return
        }
        let trace = CombatTrace(dogs: dogs, collision: collision, body: rig.body)
        // The original passes the last stored attack position to the gun trace.
        let origin = previousHand ?? rig.grip(player, weapon, overlay, pitch, twist).hand
        let turn = Int(controls.axis(.right, .left))
        if switching != nil {
            advanceSwitch(step, &player, origin: origin, turn: turn, trace: trace)
        } else {
            updateLock(player, origin: origin, turn: turn, trace: trace)
        }
        var incline: Float = 0
        var swivel: Float = 0
        if let i = target, let body = trace.bodies[i] {
            let delta = body.center - origin
            let direction = SIMD2(body.center.x,body.center.z) - player.groundPosition
            if switching == nil && (!aimRules.extraAutoAiming || weapon == .pipe) {
                player.aim(at: direction, limit: .pi * step.seconds)
            }
            if weapon != .pipe && simd_length_squared(delta) > 1e-8 {
                let bearing = switching.flatMap { $0.stage == .attack ? nil : Float($0.aim) * .pi / 2048 } ?? direction.yaw
                swivel = (bearing - player.yaw).wrapped.clamped(-.pi*0.1875 ... .pi*0.1875)
                incline = (Float(targetPitch - 1024) * .pi / 2048).clamped(-.pi*0.3125 ... .pi*0.3125)
            }
        }
        // player_control.c combat flex constants, sampled on the 120 Hz clock.
        let frame = Int(flexTicks * 25 / 120)
        let rate = weapon == .handgun ? 20 : 26
        let wait = weapon == .handgun ? 2 : 3
        let ramp = max(0, frame + 1 - wait)
        let limit = Float(ramp * (rate + 2 * ramp + 4)) * 30 / 25 * .pi / 2048
        if initialPitch == 0 {
            pitch = incline.clamped(-limit...limit)
            twist = swivel.clamped(-limit...limit)
        } else {
            let change = Float(frame * (rate + frame)) * 30 / 25 * .pi / 2048
            pitch = initialPitch + (incline - initialPitch).clamped(-change...change)
            twist = swivel
        }
        flexTicks = min(120, flexTicks + step.frames)
        let grip = rig.grip(player, weapon, overlay, pitch, twist)
        let hand = weapon == .pipe ? grip.hand : GunRay.joint(grip.hand)
        // Preserve the actual sample at the last player poll. Intermediate
        // locomotion and presentation ticks must not move the ray origin.
        if switching == nil || ticks == 0 || step.control > 0 { previousHand = hand }
        if phase == .aiming && target != nil { aimTicks += step.frames }
        if effects.flash != nil { effects.follow(grip.tip) }
        guard !gunFired else { return }
        if phase == .firing {
            gunFired = true
            guard ammunition.fire(weapon) else {
                // Player_CombatAnimUpdate jumps to the final key minus
                // three before the animation advances on this same poll.
                play(.empty(weapon), at: listenerPlayer, volume: 128)
                noise = 32
                dryFire = true
                return
            }
            play(.attack(weapon), at: listenerPlayer, volume: 128)
            let lock = target.map { AimLock(index: $0, pitch: targetPitch) }
            let ray = trace.gunRay(from: origin, hand: hand, yaw: player.yaw, lock: lock, rules: aimRules)
            noise = 200
            let flash = GunRay(origin: origin, yaw: ray.yaw, pitch: min(1664, max(384, targetPitch)))
            effects.shoot(at: grip.tip, direction: flash.direction(), shotgun: weapon == .shotgun)
            let distance = target.map { simd_distance(player.position,dogs[$0].position) }
            let hits = spread.fire(weapon: weapon, ray: ray, ticks: Int(aimTicks), distance: distance, trace: trace,
                                   dark: aimRules.dark, fallen: target.map { trace.flagged.contains($0) } ?? false)
            // Combat_HitApply accumulates every pellet before the enemy
            // update consumes damage once. Neither gun adds a push vector.
            var damage = Array(repeating: 0, count: dogs.count)
            for hit in hits {
                if damage[hit.index] == 0 { play(.impact(weapon), at: hit.point, volume: 192) }
                damage[hit.index] += hit.damage
                effects.hit(at: hit.point, size: weapon == .shotgun ? 2 : 3,
                            owner: hit.index, anchor: trace.bodies[hit.index]?.center ?? hit.point,
                            ground: collision.ground)
                hitTicks = 22
            }
            for i in dogs.indices where damage[i] > 0 {
                dogs[i].hit(damageQ12: damage[i], heading: player.yaw)
            }
        } else if let strike = phase.strike,
                  let hit = pipeSwing.advance(strike, offset: upper.frame - clip.keys.lowerBound,
                                              player: player.position, hand: grip.hand, tip: grip.tip, trace: trace) {
            for contact in hit.contacts {
                let i = contact.index
                guard let body = trace.bodies[i] else { continue }
                play(.impact(weapon), at: contact.point, volume: 192)
                let multiplier = dogs[i].hasDetectedPlayer ? 1 : 4
                dogs[i].hit(damageQ12: spread.damageQ12(strike.damage) * multiplier,
                            heading: player.yaw, impulse: hit.impulse)
                effects.hit(at: contact.point, size: strike == .heavy ? 4 : 3, owner: i,
                            anchor: body.center, ground: collision.ground)
            }
            hitTicks = 22
        }
    }

    private mutating func resetAction() {
        enter(.lowered)
        action = nil
        actionTicks = 0
        finisher = nil
        reload = false
        selection = nil
        pitch = 0
        twist = 0
        previousHand = nil
        target = nil
        trigger.clearHistory()
    }

    private mutating func tryFinish(_ player: TownPlayer) -> Bool {
        guard trigger.requested, phase == .lowered || phase == .aiming,
              let move = FinishingMove.select(from: player.position, yaw: player.yaw,
                                              changingGait: player.changingGait,
                                              aimedGun: weapon != .pipe && (aim || phase == .aiming),
                                              held: trigger.choice == .hold, dogs: dogs, body: rig.body) else { return false }
        guard trigger.choice != nil else { return true }
        resetAction()
        action = move.clip
        finisher = move.slot
        return true
    }

    private mutating func updatePlayer(_ step: CombatStep, _ player: inout TownPlayer, controls: Set<Control>, running: Bool,
                                       collision: TownCollision) {
        if let clip = action {
            actionTicks += step.frames
            if actionTicks < clip.duration {
                if let i = finisher, dogs[i].hp > 0 {
                    let body = rig.body(dogs[i])
                    let delta = SIMD2(body.center.x, body.center.z) - player.groundPosition
                    player.aim(at: delta, limit: 8.5 * .pi / 180 * 25 * step.seconds)
                    let stomp = clip.keys.lowerBound == 485
                    let window = stomp ? 8...13 : 13...20
                    let pose = clip.pose(actionTicks)
                    if window.contains(pose.frame - clip.keys.lowerBound), dogs[i].prone {
                        let line = rig.foot(player, pose)
                        defer { previousFoot = line }
                        guard let point = line.strike(body, previous: previousFoot, attack: stomp ? .stomp : .kick),
                              !collision.obstructed(from: line.hand, to: point) else { return }
                        let kick = SIMD3(line.direction.x, 0, line.direction.z)
                        let impulse = stomp || kick == .zero ? SIMD3<Float>.zero : simd_normalize(kick) * 0.25
                        dogs[i].hit(damageQ12: spread.damageQ12(1000), heading: player.yaw, impulse: impulse)
                        effects.hit(at: point, size: stomp ? 3 : 2, owner: i, anchor: body.center, ground: collision.ground)
                        play(.cue(.finish), at: point, volume: 192)
                        hitTicks = 22
                    }
                }
                return
            }
            action = nil
            finisher = nil
        }
        if tryFinish(player) {
            player.stage(.idle, seconds: 0, collision: collision)
            return
        }
        // Player_Update masks action input during the walk/run link.
        if player.changingGait && phase == .lowered {
            trigger.clearHistory()
        } else {
            updateWeapon(step)
        }
        let aiming = phase != .lowered && phase != .lowering && phase != .reload
        let input = aiming && target != nil ? controls.subtracting([.left, .right]) : controls
        let previous = player.sample.frame
        player.update(step.seconds, controls: input, running: running && !aiming, collision: collision)
        listenerPlayer = player.position
        footstep(player, previous: previous)
        for dog in dogs where dog.collidable {
            player.resolveContact(with: rig.cylinder(dog), collision: collision)
        }
        listenerPlayer = player.position
        targeting(step, &player, controls: controls, collision: collision)
    }

    // Player_FootstepSfxPlay and sd_call.c. The contact also emits a
    // short hearing signal. Do not tie detection to audio playback.
    private mutating func footstep(_ player: TownPlayer, previous: Int) {
        let frame = player.sample.frame
        guard frame != previous else { return }
        let running: Bool, quiet: Bool
        switch frame {
        case 6, 18, 52, 63, 209, 211: (running, quiet) = (false, false)
        case 83, 93, 108, 118, 187, 191, 200, 204: (running, quiet) = (false, true)
        case 31, 41, 125, 131, 139, 145: (running, quiet) = (true, false)
        default: return
        }
        let pitch = running ? 32 + stepRandom.rand16() % 64 : stepRandom.rand16() % 32 - 16
        // field_10C is u8, even for signed turn and sidestep pitches.
        noise = UInt8(truncatingIfNeeded: pitch + (running ? 64 : (quiet ? 0 : 16)))
        play(.cue(.concrete), at: player.position, volume: running ? 128 : (quiet ? 24 : 64), pitch: pitch)
    }

    mutating func tick(_ step: CombatStep, player: inout TownPlayer, controls: Set<Control>, running: Bool, collision: TownCollision,
                       camera: CameraPose? = nil) {
        guard step.delta > 0 else { return }
        listener = camera ?? CameraPose(position: player.position, yaw: player.yaw, pitch: 0)
        listenerPlayer = player.position
        presentationTime += step.frames
        while presentationTime >= 1 {
            presentationTime -= 1
            effects.advance(ground: collision.ground) { i in
                i == -1 ? player.position + [0,1.1,0] : rig.body(dogs[i]).center
            }
            hitTicks = max(0, hitTicks - 1)
            hurtTicks = max(0, hurtTicks - 1)
        }
        let delta = step.delta
        var hurtCue = false
        if let slot = injury.attacker {
            let from = fullBody ?? player.sample
            let heading = Int((dogs[slot].yaw * 2048 / .pi).rounded()) - Int((player.yaw * 2048 / .pi).rounded())
            let first = injury.receive(heading: heading, changingGait: player.changingGait)
            if first || injury.dead {
                damageFrom = from
                damageUpper = overlay
                resetAction()
                player.stage(.idle, seconds: 0, collision: collision)
                hurtTicks = 30
            }
            if first {
                play(.cue(.bite), at: player.position, volume: 32)
                hurtCue = true
            }
        }
        let poll = step.control > 0
        // ReceiveDamage writes 64 before Player_LogicUpdate halves it.
        if hurtCue { noise = 32 }
        else if poll { noise >>= 1 }
        trigger.sample(poll: poll, aimedGun: weapon != .pipe && phase != .lowered && phase != .lowering)
        let blocked = injury.animation != nil
        if let cue = injury.advance(delta: delta) {
            play(.cue(cue), at: player.position, volume: 128)
            noise = 64
        }
        if damageBlend >= 1 {
            damageFrom = nil
            damageUpper = nil
        }
        guard !injury.dead else { return }
        if !blocked {
            updatePlayer(step, &player, controls: controls, running: running, collision: collision)
        }
        awake = awake || phase != .lowered || dogs.contains { simd_distance($0.point, player.groundPosition) < 4 }
        for i in dogs.indices {
            // charaGroupFlags[3] admits just one Groaner until landing or interruption.
            let canAttack = !dogs.contains { $0.attacking } && injury.protection == nil
            let obstacles: [ActorCylinder] = dogs[i].planning(step) ? dogs.indices.compactMap { j in
                j != i && dogs[j].collidable ? rig.cylinder(dogs[j]) : nil
            } : []
            // ControlJumpAttack reads the last collision shape and key
            // before this update moves or animates the Groaner.
            if dogs[i].phase == .leap {
                let cylinder = rig.cylinder(dogs[i])
                if let bite = dogs[i].bite(player: player.position, cylinder: cylinder, collision: collision) {
                    effects.hit(at: bite, size: 2, owner: -1, anchor: player.position + [0,1.1,0], ground: collision.ground)
                    injury.contact(spread.damageQ12(10), from: i)
                }
            }
            dogs[i].advance(step, towards: player.position, awake: awake, canAttack: canAttack,
                            collision: collision, random: &behavior, actors: obstacles, noise: Int(noise),
                            targeted: target == i)
            if dogs[i].collidable {
                for j in dogs.indices where j != i && dogs[j].collidable {
                    let shape = rig.cylinder(dogs[i])
                    let obstacle = rig.cylinder(dogs[j])
                    dogs[i].resolveContact(shape, with: obstacle, collision: collision)
                }
                let shape = rig.cylinder(dogs[i])
                dogs[i].resolveContact(shape, with: .harry(player.position), collision: collision)
            }
            let point = dogs[i].position
            dogs[i].audio(delta: delta, random: &audioRandom) { cue, volume, pitch in
                sounds.append(CombatSound(.cue(cue), at: point, volume: volume,
                                          pitch: pitch, player: listenerPlayer, camera: listener))
            }
        }
    }
}
