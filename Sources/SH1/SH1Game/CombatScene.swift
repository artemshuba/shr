import Foundation
import SHCore
import SH1Assets
import simd

package enum CombatKey: Sendable {
    case select(Weapon), aim, attack, reload
}

package struct CombatStatus: Equatable, Sendable {
    package let rules: CombatRules
    package let weapon: Weapon
    package let rounds, reserve, powerSeconds: Int?
    package let unlimited: Bool
    package let hp, enemies: Int
    package let reloading, hit, hurt: Bool
}

/// Isolated practice encounter. The story dispatcher has no rows in this mode.
package struct CombatScene: Sendable {
    enum Phase {
        case lowered, raising, aiming, switching, priming, lowering, firing, swing, followThrough, heavy, reload

        var isSwing: Bool { self == .swing || self == .heavy || self == .followThrough }
    }

    private(set) var gas = GasWeapon()
    private var slash = GasSlash()
    private var drillRow = WeaponTrack.Row.light
    private var warmRaise = false

    // The animation row and attack number change on separate updates.
    // The drill always uses attack 2, including both angled thrusts.
    var gasAttack: MeleeSweep.Attack? {
        switch weapon {
        case .drill: return .drill
        case .chainsaw:
            let saw = MeleeWeapon.chainsaw
            if phase == .heavy && track?.row == .heavy { return saw.heavy.attack }
            if phase == .followThrough && track?.row == .follow { return saw.follow.attack }
            return saw.light.attack
        default: return nil
        }
    }

    private var swingRow: WeaponTrack.Row {
        if weapon == .drill { return drillRow }
        return phase == .heavy ? .heavy : phase == .followThrough ? .follow : .light
    }

    private var strike: MeleeSweep.Attack? {
        switch phase {
        case .swing: weapon.melee?.light.attack
        case .heavy: weapon.melee?.heavy.attack
        case .followThrough: weapon.melee?.follow.attack
        default: nil
        }
    }

    package private(set) var sounds: [CombatSound] = []
    private var listener = CameraPose(position: .zero, yaw: 0, pitch: 0)
    private var listenerPlayer = SIMD3<Float>.zero

    mutating func clearSounds() { sounds.removeAll(keepingCapacity: true) }

    private mutating func play(_ sample: CombatSound.Sample, at point: SIMD3<Float>, volume: Int, pitch: Int? = nil) {
        sounds.append(CombatSound(sample, at: point, volume: volume, pitch: pitch, player: listenerPlayer, camera: listener))
    }

    private(set) var random: CombatRandom
    package private(set) var effects = CombatEffects()
    private let rig: CombatRig
    private(set) var target: Int?
    private var cameraTracker = CameraEnemy.Tracker()
    private var switching: AimSwitch?
    private var raising: AimSteering?
    private var attackEntryKey = 0
    private var directShot = false
    private(set) var flex = PlayerFlex()
    package var twist: Float { Float(flex.yaw) * .pi / 2048 }
    package var pitch: Float { Float(flex.pitch) * .pi / 2048 }
    private(set) var rules: CombatRules
    var aimRules: AimRules {
        get { rules.aim }
        set { rules.aim = newValue }
    }
    private var targetPitch = 1024
    private var lastPlayerPosition: SIMD3<Float>?
    private var lastEnemyPosition: SIMD3<Float>?
    private(set) var finisher: FinisherPlayback?
    package var fullBody: PoseSample? {
        injury.pin?.playback.pose ?? (reacting ? injury.animation?.pose : finisher?.playback.pose)
    }
    package var reacting: Bool { injury.reacting || injury.pin != nil }
    package var reaction: HarryReaction { injury.pin != nil ? .pinned : injury.footBank ? .feet : .torso }
    package private(set) var actionFrom: PoseSample?
    package private(set) var actionUpper: PoseSample?
    package var actionBlend: Float {
        let playback = injury.pin?.playback ?? injury.animation ?? finisher?.playback
        return Float(playback?.blend ?? 4096) / 4096
    }

    private(set) var aimTime = 0 // player field_104, Q12 seconds
    private var previousAttackOrigin: SIMD3<Float>?
    private var melee = MeleeSweep()
    package private(set) var enemies: [CombatActor]
    private var pendingReplies = 0
    package private(set) var weapon = Weapon.handgun
    private(set) var phase = Phase.lowered
    var injury: PlayerInjury
    var hp: Int { injury.hp }
    private var presentationTime = 0.0
    var ammunition = CombatAmmunition()
    private var entered = false
    private(set) var track: WeaponTrack?
    private var base = PoseSample(frame: 503)
    private var splitBase = false
    private var strikeOffset: Int?
    private var swingSoundPlayed = false
    private var awake = false
    private(set) var noise: UInt8 = 0
    private var feet = PlayerFootsteps()
    private var aim = false
    private var trigger = CombatTrigger()
    private var chain = false
    private var reload = false
    private var gunFired = false
    private var reloadSoundPlayed = false
    private var hitTicks = 0
    private var hurtTicks = 0
    private var selection: Weapon?
    private var struggle = StruggleInput()
    private var action = false       // the attack button as it is held now
    private var captor: Int?         // the Romper that has Harry
    private var rounds: Int { ammunition[weapon].loaded }

    init(collision: TownCollision, rig: CombatRig, spawns: [SIMD2<Float>] = [[-5.5,-146], [-8,-143]],
         stats: GroanerStats? = nil, random: CombatRandom = CombatRandom(), rules: CombatRules = CombatRules(),
         player: TownPlayer? = nil) {
        self.rules = rules
        injury = PlayerInjury(difficulty: rules.difficulty, location: collision.location)
        self.rig = rig
        var stream = random
        enemies = rules.opponents.spawn(spawns: spawns,stats: stats,player: player,rig: rig,
                                           collision: collision,rules: rules,random: &stream)
        self.random = stream
    }

    private var tracking: Bool { phase != .lowered && phase != .lowering && phase != .reload }

    mutating func cameraSubject(_ player: TownPlayer, turnRate: Float, elapsed: Int) -> CameraSubject {
        var subject = CameraSubject(player, turnRate: turnRate)
        subject.enemy = cameraTracker.update(center: subject.center, elapsed: elapsed,
                                             aimedAt: tracking ? target : nil, count: enemies.count) { i in
            let actor = enemies[i]
            return CameraEnemy.Actor(position: actor.position, health: actor.healthQ12, knockedDown: actor.lowAimPriority)
        }
        return subject
    }

    package var gasVoices: [GasVoice] {
        gas.voices(weapon, player: listenerPlayer, camera: listener)
    }

    package var status: CombatStatus {
        CombatStatus(rules: rules, weapon: weapon, rounds: weapon.hasMagazine ? rounds : nil,
                     reserve: !weapon.hasMagazine || ammunition.unlimited ? nil : ammunition[weapon].reserve,
                     powerSeconds: weapon.isGasPowered ? (gas.remaining + 4095) >> 12 : nil,
                     unlimited: ammunition.unlimited, hp: hp,
                     enemies: enemies.filter { $0.hp > 0 }.count,
                     reloading: phase == .reload, hit: hitTicks > 0, hurt: hurtTicks > 0)
    }

    package var overlay: PoseSample? { phase == .lowered ? nil : track?.sample }
    package var upper: PoseSample { track?.sample ?? base }
    package var torsoPose: PoseSample? { overlay ?? (splitBase ? base : nil) }
    package var fall: PoseSample? { injury.dead ? injury.animation?.pose : nil }

    mutating func key(_ key: CombatKey, down: Bool) {
        switch key {
        case .select(let value):
            if down && !reacting { selection = value }
        case .aim: aim = down
        case .attack:
            action = down
            trigger.set(down, queue: !reacting && finisher == nil && phase != .swing && phase != .reload)
        case .reload:
            if down && !reacting { reload = true }
        }
    }

    mutating func stop() {
        if switching != nil { enter(.lowering) }
        aim = false
        action = false
        trigger = CombatTrigger()
        reload = false
        chain = false
        selection = nil
    }

    private mutating func enter(_ next: Phase) {
        phase = next
        if next == .lowering || next == .lowered { slash = GasSlash() }
        if next == .raising { warmRaise = weapon.isGasPowered && gas.powered }
        switching = nil
        raising = nil
        // The empty trigger requests a reload only. A shot after the
        // transfer requires a held button or a new press.
        if next == .reload { trigger.consume() }
        chain = false
        entered = true
        swingSoundPlayed = false
        gunFired = false
        reloadSoundPlayed = false
        melee = MeleeSweep()
        if next != .firing && next != .priming { aimTime = 0 }
    }

    // The lower controller runs first, before an attack changes the
    // upper state. If moving, the motor keeps its own locomotion row.
    private func stance(locked: Bool, prior: WeaponTrack?) -> PlayerMotor.Stance {
        let row: WeaponTrack.Row?
        switch phase {
        case .lowered: row = nil
        case .raising: row = warmRaise ? .warm : locked ? .locked : weapon.freeRaise
        case .aiming:
            if !weapon.isMelee && !locked && (track?.row == .freeShot || (weapon == .rifle && track?.row == .shot)) {
                row = .recover
            } else {
                row = prior?.row ?? .ready
            }
        case .lowering: row = .lower
        case .priming, .firing:
            row = directShot ? .shot : .freeShot
        case .switching: row = switching?.stage == .attack ? .shot : prior?.row ?? .ready
        case .reload: row = .reload
        case .swing:
            // Player_LowerBodyUpdate 6438–6460. The tap bit normally
            // lasts into the next poll. When it drops, the saw legs
            // wait for the torso to enter status 63.
            if weapon == .chainsaw && entered && !trigger.shooting {
                row = prior?.row ?? .ready
            } else {
                row = swingRow
            }
        case .followThrough: row = track?.row == .follow && track?.linking == false ? .follow : .light
        case .heavy: row = .heavy
        }
        let restart = entered && (phase == .priming || phase == .swing || phase == .heavy || phase == .reload)
        return PlayerMotor.Stance(weapon: weapon, phase: phase, locked: locked, lowerRow: row,
                                  upperLinked: track?.linking != true, restart: restart,
                                  follow: row == .follow ? track : nil, upperKey: track?.key)
    }

    private mutating func playRow(_ row: WeaponTrack.Row, delta: Int, restart: Bool = false) {
        if track?.row != row || restart {
            track = WeaponTrack(row, weapon: weapon, key: upper.frame, alpha: track?.alpha ?? 0)
        }
        track?.advance(delta)
    }

    private mutating func fire(delta: Int) {
        enter(.firing)
        if rounds == 0, let end = track?.end { track?.seek(end - 3) }
        track?.advance(delta)
    }

    private mutating func updateWeapon(_ step: CombatStep, player: inout TownPlayer) {
        // The incoming upper state owns this delta. The first shot keeps
        // accruing through the link and recoil. The final key clears it.
        if target != nil {
            switch phase {
            case .aiming, .priming, .firing: aimTime += step.delta
            case .switching where switching?.stage == .attack: aimTime += step.control
            default: break
            }
        }
        let start = entered
        // PlayerFlag_Unk11 depends on the incoming, unlocked Aim row.
        // On the tick finishing AimStart, that branch has not run yet.
        let aimedAttack = phase == .aiming && target == nil && track?.finished == true &&
            track?.status != 57 && track?.status != 69
        entered = false
        strikeOffset = nil
        // Controls read the incoming key. A change of state selects a
        // link on the next player update, then both masks advance.
        switch phase {
        case .lowered: track = nil
        case .raising:
            let row: WeaponTrack.Row = warmRaise ? .warm : target == nil ? weapon.freeRaise : .locked
            if weapon.isGasPowered && !warmRaise, let track, track.status == 57,
               track.key >= (weapon == .chainsaw ? 573 : 577), !gas.powered {
                gas.start(weapon)
                noise = 64
            }
            guard track?.row == row && track?.finished == true,
                  target == nil || raising?.aligned == true else {
                playRow(row, delta: step.delta)
                return
            }
            if weapon.isGasPowered && !warmRaise { gas.finishStart() }
            enter(.aiming)
        case .switching: return
        case .priming:
            guard switching == nil else { return }
            // Unk36 can include lead-in frames. Both paths use the
            // incoming Unk30 start as the shot window.
            let row: WeaponTrack.Row = directShot ? .shot : .freeShot
            if !start, track?.row == row, track?.linking == false, upper.frame >= weapon.shotKey {
                fire(delta: step.delta)
            } else {
                playRow(row, delta: step.delta, restart: start)
            }
            return
        case .firing:
            if track?.finished == true { enter(.aiming) }
            else { track?.advance(step.delta) }
            return
        case .swing, .followThrough, .heavy:
            let row = swingRow
            if weapon.isGasPowered && gas.powered { noise = 64 }
            if !start, let track, track.row == row, !track.linking {
                let key = track.key
                let window = weapon.melee?.chain ?? 0..<0
                if phase == .swing && trigger.pulse != nil && window.contains(key) { chain = true }
                if phase == .swing && chain && key >= window.upperBound {
                    enter(.followThrough)
                    playRow(.follow, delta: step.delta)
                    entered = false
                    return
                }
                if track.finished {
                    let ready = weapon.melee?.ready.keys.upperBound ?? 583
                    self.track = WeaponTrack(.ready, weapon: weapon, key: ready)
                    self.track?.seek(ready)
                    enter(.aiming)
                    return
                }
                let offset = key - track.start
                if !gas.powered, let attack = gasAttack, attack.window.contains(offset) {
                    strikeOffset = offset
                }
                if !weapon.isGasPowered, let strike, strike.window.contains(offset) {
                    strikeOffset = offset
                    if !swingSoundPlayed {
                        noise = 64
                        play(.attack(weapon), at: listenerPlayer, volume: 128)
                        swingSoundPlayed = true
                    }
                }
            }
            playRow(row, delta: step.delta, restart: start)
            return
        case .aiming:
            if weapon.isGasPowered {
                target = nil
                if gas.powered {
                    playRow(.running, delta: step.delta)
                } else {
                    // With no power the old controller resets to the
                    // beginning of the cold row until the tool is lowered.
                    track = WeaponTrack(.ready, weapon: weapon, key: 568)
                    track?.seek(568)
                }
            }
            if target == nil && !weapon.isMelee && !(aimedAttack && trigger.requested) &&
               (track?.row == .freeShot || track?.row == .recover || (track?.row == .change && weapon != .rifle) ||
                track?.row == .locked || track?.row == .shot) {
                playRow(.recover, delta: step.delta)
            }
        case .reload:
            if let track, track.row == .reload, let gun = weapon.gun, !reloadSoundPlayed,
               upper.frame >= track.start + gun.reloadOffset {
                play(.reload(weapon), at: listenerPlayer, volume: 128)
                noise = 32
                reloadSoundPlayed = true
            }
            guard track?.row == .reload && track?.finished == true else {
                playRow(.reload, delta: step.delta)
                return
            }
            ammunition.refill(weapon)
            track = WeaponTrack(.ready, weapon: weapon, key: 588)
            track?.seek(588)
            track?.advance(step.delta)
            target = nil
            enter(.aiming)
        case .lowering:
            guard selection != nil || track?.row == .lower && track?.finished == true else {
                playRow(.lower, delta: step.delta)
                return
            }
            track?.advance(step.delta)
            enter(.lowered)
            if selection == nil { return }
        }

        if let selection {
            self.selection = nil
            if weapon != selection {
                gas = GasWeapon()
                weapon = selection
                player.releaseWeapon()
                base = player.motor?.torso.sample ?? player.sample
                previousAttackOrigin = nil
                flex = PlayerFlex()
                // A retained firearm lock cannot drive a melee raise.
                // The new equipment performs its own search below.
                target = nil
                targetPitch = 1024
                reload = false
                track = nil
                enter(.lowered)
            }
        }
        let wantsAttack = trigger.requested
        if phase == .aiming && !aim && !wantsAttack && !reload {
            enter(.lowering)
            return
        }
        // R is an arena shortcut. Automatic reload needs an empty
        // raised gun. A new raise itself fills silently.
        if reload && ammunition.canReload(weapon) {
            reload = false
            enter(.reload)
            return
        }
        reload = false
        if phase == .lowered {
            if aim || wantsAttack {
                ammunition.refill(weapon)
                enter(.raising)
            }
        } else if wantsAttack && (track?.finished == true ||
                                  (weapon.isGasPowered && track?.linking == false)) {
            if weapon.isMelee {
                guard let choice = trigger.choice else { return }
                trigger.consume()
                enter(choice == .hold && weapon != .drill ? .heavy : .swing)
            } else if rounds == 0 && ammunition.canReload(weapon) {
                enter(.reload)
            } else {
                trigger.consume()
                attackEntryKey = upper.frame
                directShot = aimedAttack
                enter(.priming)
            }
        }
    }

    /// Re-evaluate the incoming AimStartTargetLock before the weapon can
    /// consume the end key. No turn is due on the initial button press.
    private mutating func advanceRaise(_ step: CombatStep, _ player: inout TownPlayer, trace: CombatTrace) {
        guard let origin = previousAttackOrigin else { return }
        updateLock(player, origin: origin, turn: 0, trace: trace)
        guard let target, let body = trace.bodies[target] else {
            enter(.aiming)
            return
        }
        let heading = GroanerMovement.units(player.yaw)
        let direction = SIMD2(body.center.x, body.center.z) - player.groundPosition
        var state = raising ?? AimSteering(body: heading, aim: heading)
        state.step(from: heading, to: GroanerMovement.units(direction.yaw), extra: aimRules.extraAutoAiming,
                   atEnd: track?.row == .locked && track?.finished == true, delta: step.control)
        raising = state
        if !aimRules.extraAutoAiming && step.control > 0 { player.faceInCombat(state.body) }
    }

    private mutating func beginSwitch(_ player: TownPlayer, reference: Float?, throughAttack: Bool, key: Int? = nil) {
        let start = Int((player.yaw * 2048 / .pi).rounded())
        let bearing = Int(((reference ?? player.yaw) * 2048 / .pi).rounded())
        if !throughAttack { flex.changeTarget() }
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
        track = state.track
        if !aimRules.extraAutoAiming {
            player.faceInCombat(state.body)
        }
        switch state.stage {
        case .lost:
            target = nil
            targetPitch = 1024
            trigger.consume()
            enter(.aiming)
        case .fire:
            directShot = true
            fire(delta: step.control)
        case .locked where state.ready && priorKey == weapon.lockKey:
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
        let startsAttack = entered && (phase == .priming || phase.isSwing)
        let search: AimRules.Search?
        if startsAttack {
            search = aimRules.attack(weapon)
        } else if phase == .aiming && !weapon.isMelee && turn != 0 && target != nil {
            search = aimRules.change(turn)
        } else if !weapon.isMelee && (phase == .raising) {
            let firstRaise = entered && phase == .raising
            search = firstRaise || target != nil ? aimRules.raise : nil
        } else if phase == .aiming, let target,
                  lastPlayerPosition != player.position || lastEnemyPosition != enemies[target].position {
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
                if lock != nil { beginSwitch(player, reference: reference, throughAttack: false, key: upper.frame) }
                target = lock?.index
            case .nearest where phase == .priming && lock != nil && lock?.index != target:
                // PlayerFlag_Unk9 carries an attack through the switch.
                // Neither a round nor an attack sound is due on this tick.
                beginSwitch(player, reference: reference, throughAttack: true, key: attackEntryKey)
                target = lock?.index
            case .nearest where phase == .priming:
                directShot = lock != nil || directShot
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
        lastEnemyPosition = target.map { enemies[$0].position }
        if target != oldTarget {
            aimTime = 0
        }
    }

    private mutating func targeting(_ step: CombatStep, _ player: inout TownPlayer, controls: Set<Control>,
                                     collision: TownCollision, raiseTrace: CombatTrace?) {
        guard tracking else {
            target = nil
            // Player_CombatUpdate 7787–7813 stores the right foot below
            // Aim and the right hand while reloading. The next lock
            // search reads this coordinate before updating the bones.
            if phase == .reload {
                previousAttackOrigin = rig.grip(player, weapon, torsoPose, 0, 0, nil).hand
            } else {
                previousAttackOrigin = rig.restingFoot(player, weapon)
            }
            if phase == .lowering { flex.lower(delta: step.control) }
            else { flex = PlayerFlex() }
            return
        }
        let trace = raiseTrace ?? CombatTrace(enemies: enemies, collision: collision, body: rig.volume)
        // The original passes the last stored attack position to the gun trace.
        let origin = previousAttackOrigin ?? rig.grip(player, weapon, torsoPose, pitch, twist, nil).hand
        let turn = Int(controls.axis(.right, .left))
        let switchingBeforePoll = switching != nil
        if switchingBeforePoll {
            advanceSwitch(step, &player, origin: origin, turn: turn, trace: trace)
        } else if raiseTrace == nil || phase == .priming {
            updateLock(player, origin: origin, turn: turn, trace: trace)
        }
        var beamYaw = GroanerMovement.units(player.yaw)
        if let i = target, let body = trace.bodies[i] {
            let direction = SIMD2(body.center.x,body.center.z) - player.groundPosition
            let bearing = GroanerMovement.units(direction.yaw) & 4095
            if phase.isSwing && !entered && !aimRules.extraAutoAiming && step.control > 0,
               trace.lock(from: origin, yaw: player.yaw, previous: i, search: aimRules.attack(weapon))?.index == i {
                let yaw = AimSteering.pipe(body: GroanerMovement.units(player.yaw), target: bearing, delta: step.control)
                player.faceInCombat(yaw)
            }
            let heading = GroanerMovement.units(player.yaw) & 4095
            let state: PlayerFlex.Phase
            if let switching {
                switch switching.stage {
                case .turning: state = switchingBeforePoll ? .switching : .change
                case .locked: state = switching.ready ? .locked : .aligning
                default: state = .firing
                }
            } else {
                switch phase {
                case .raising: state = .raising
                case .firing: state = .firing
                default: state = .locked
                }
            }
            let angle = switching.flatMap { $0.stage == .attack ? nil : $0.aim } ?? raising?.aim ?? bearing
            if weapon == .blaster {
                beamYaw = aimRules.extraAutoAiming ? angle : AimOffset(from: origin, to: body.center).yaw
            }
            if phase != .raising || !entered {
                flex.aim(weapon: weapon, phase: state, inclination: targetPitch, direction: angle, body: heading,
                         aligned: switching?.stage != .turning, delta: step.control)
            }
        } else {
            flex.lower(delta: step.control)
        }
        let grip = rig.grip(player, weapon, torsoPose, pitch, twist, strike?.range.upperBound)
        let hand = weapon.isMelee ? grip.hand : GunRay.joint(grip.hand)
        // Preserve the actual sample at the last player poll. Intermediate
        // locomotion and presentation ticks must not move the ray origin.
        if switching == nil || entered || step.control > 0 { previousAttackOrigin = hand }
        if weapon == .blaster, let track, track.status >= 57, track.key >= 574 {
            // Player_CombatUpdate 7958–7991. Practice uses the regular
            // map's beam callback even on the otherwise empty opening.
            effects.beam = BlasterBeam(muzzle: grip.tip, player: player.position, yaw: beamYaw,
                                       pitch: targetPitch, color: rules.blasterColor, trace: trace)
        }
        if let attack = gasAttack {
            cut(attack, grip: grip, player: player, trace: trace)
            return
        }
        if effects.flash != nil { effects.follow(grip.tip) }
        guard !gunFired else { return }
        if phase == .firing {
            gunFired = true
            guard let gun = weapon.gun, ammunition.fire(weapon) else {
                // Player_CombatAnimUpdate jumps to the final key minus
                // three before the animation advances on this same poll.
                play(.empty(weapon), at: listenerPlayer, volume: 128)
                noise = 32
                return
            }
            play(.attack(weapon), at: listenerPlayer, volume: weapon == .blaster ? 48 : 128)
            let lock = target.map { AimLock(index: $0, pitch: targetPitch) }
            let ray = weapon == .blaster && aimRules.extraAutoAiming && effects.beam != nil
                ? GunRay(origin: origin, yaw: beamYaw, pitch: targetPitch)
                : trace.gunRay(from: origin, hand: hand, yaw: player.yaw, lock: lock, rules: aimRules)
            noise = 200
            if weapon != .blaster {
                effects.shoot(at: grip.tip, yaw: ray.yaw, pitch: min(1664, max(384, targetPitch)),
                              weapon: weapon, random: &random)
            }
            let victim = target.map {
                ShotTarget(from: player.position, to: enemies[$0].position, fallen: trace.flagged.contains($0))
            }
            let hits = random.fire(weapon: weapon, ray: ray, aimTime: aimTime, target: victim, trace: trace,
                                   dark: aimRules.dark, blaster: rules.blasterColor) {
                index, point, stream in
                effects.hit(at: point, size: gun.bloodSize, owner: index, blood: enemies[index].blood,
                            anchor: trace.bodies[index]?.center ?? point,
                            camera: listener, surface: collision.bloodSurface, random: &stream)
            }
            // Combat_HitApply accumulates every pellet before the enemy
            // update consumes damage once. Only the rifle imparts momentum.
            var damage = Array(repeating: 0, count: enemies.count)
            var impulse = Array(repeating: SIMD3<Float>.zero, count: enemies.count)
            for hit in hits {
                if weapon != .blaster && damage[hit.index] == 0 {
                    play(.impact(weapon), at: hit.point, volume: 192)
                }
                damage[hit.index] += hit.damage
                impulse[hit.index] += hit.impulse
                hitTicks = 22
            }
            for i in enemies.indices where damage[i] > 0 {
                enemies[i].hit(damageQ12: damage[i], attack: weapon.shotID, heading: player.yaw, impulse: impulse[i])
            }
        } else if let strike, let strikeOffset,
                  let hit = melee.advance(strike, offset: strikeOffset,
                                              player: player.position, hand: grip.hand, tip: grip.tip, trace: trace) {
            apply(hit, strike: strike, trace: trace, heading: player.yaw)
        }
    }

    private mutating func cut(_ attack: MeleeSweep.Attack, grip: CombatRig.Grip, player: TownPlayer,
                              trace: CombatTrace) {
        guard let track, !track.linking, phase != .raising,
              gas.powered || strikeOffset != nil else {
            slash = GasSlash()
            return
        }
        let prior = slash.flags
        guard let result = slash.advance(attack, powered: gas.cutting, time: track.time - track.start * 4096,
                                         player: player.position, hand: grip.hand, tip: grip.tip, trace: trace),
              !result.hits.isEmpty else { return }
        // Dispatch in substep then NPC slot order. Effect allocation
        // consumes random draws between hits. Each NPC reads the sum once.
        var mask = prior
        var damage = Array(repeating: 0, count: enemies.count)
        var push = Array(repeating: SIMD3<Float>.zero, count: enemies.count)
        for hit in result.hits {
            for contact in hit.contacts {
                let i = contact.index
                guard let body = trace.bodies[i] else { continue }
                if gas.cutting { gas.touch() }
                else if mask & (1 << i) == 0 { play(.cue(.finish), at: contact.point, volume: 192) }
                mask |= 1 << i
                let amount = result.roll(aware: enemies[i].hasDetectedPlayer, random: &random)
                damage[i] += amount
                push[i] += hit.impulse
                if amount != 0 || result.shock != 0 {
                    effects.hit(at: contact.point, size: attack.bloodSize, owner: i, blood: enemies[i].blood,
                                anchor: body.center, camera: listener, surface: trace.collision.bloodSurface,
                                random: &random)
                }
            }
        }
        for i in enemies.indices where damage[i] != 0 || push[i] != .zero {
            enemies[i].hit(damageQ12: damage[i], attack: attack.rawValue, heading: player.yaw, impulse: push[i])
            hitTicks = 22
        }
    }

    private mutating func apply(_ hit: MeleeSweep.Impact, strike: MeleeSweep.Attack,
                                trace: CombatTrace, heading: Float) {
        let finish = strike == .kick || strike == .stomp
        for contact in hit.contacts {
            let i = contact.index
            guard let body = trace.bodies[i] else { continue }
            play(finish ? .cue(.finish) : .impact(weapon), at: contact.point, volume: 192)
            let multiplier = enemies[i].hasDetectedPlayer ? 1 : 4
            let amount = finish && trace.flagged.contains(i) ? 1000 : strike.damage
            enemies[i].hit(damageQ12: random.damageQ12(amount) * multiplier, attack: strike.rawValue, heading: heading, impulse: hit.impulse)
            effects.hit(at: contact.point, size: strike.bloodSize, owner: i, blood: enemies[i].blood,
                        anchor: body.center, camera: listener, surface: trace.collision.bloodSurface, random: &random)
        }
        hitTicks = 22
    }

    private mutating func resetAction() {
        enter(.lowered)
        track = nil
        splitBase = false
        strikeOffset = nil
        finisher = nil
        reload = false
        selection = nil
        flex = PlayerFlex()
        previousAttackOrigin = nil
        target = nil
        trigger.clearHistory()
    }

    private mutating func tryFinish(_ player: TownPlayer) -> Bool {
        guard trigger.requested, phase == .lowered || phase == .aiming, player.motor?.canReady != false,
              let move = FinishingMove.select(from: player.position, yaw: player.yaw,
                                              changingGait: player.changingGait,
                                              aimedGun: !weapon.isMelee && (aim || phase == .aiming),
                                              held: trigger.choice == .hold, enemies: enemies, body: rig.volume) else { return false }
        guard trigger.choice != nil else { return true }
        actionFrom = player.sample
        actionUpper = torsoPose
        resetAction()
        finisher = FinisherPlayback(move, from: player.sample.frame)
        previousAttackOrigin = rig.restingFoot(player, weapon)
        return true
    }

    private mutating func updateFinisher(_ step: CombatStep, _ player: inout TownPlayer,
                                         actors: [ActorCylinder], collision: TownCollision) -> Bool {
        guard var action = finisher else { return false }
        if action.released {
            finisher = nil
            player.resumeCombat(from: action.playback.key)
            return false
        }
        let target = rig.volume(enemies[action.move.slot]).center
        let foot = previousAttackOrigin ?? player.position
        let delta = SIMD2(target.x - foot.x, target.z - foot.z)
        let result = action.advance(step, heading: GroanerMovement.units(player.yaw),
                                    bearing: GroanerMovement.units(delta.yaw))
        finisher = action
        player.faceInCombat(result.yaw)
        player.moveInCombat(step, actors: actors, collision: collision)
        listenerPlayer = player.position
        let line = rig.foot(player, action.footPose, weapon: weapon)
        previousAttackOrigin = line.hand
        guard let offset = result.offset else { return true }

        // The lock supplies the turn target. Combat_MeleeHitCheck still
        // tests every live slot, including standing actors crossing the foot.
        let trace = CombatTrace(enemies: enemies, collision: collision, body: rig.volume)
        if let hit = melee.finish(action.strike, offset: offset, player: player.position, line: line, trace: trace) {
            apply(hit, strike: action.strike, trace: trace, heading: player.yaw)
        }
        return true
    }

    private mutating func motorEffects(_ step: CombatStep, _ player: TownPlayer) {
        guard let attack = gasAttack else { return }
        let puff = effects.emitsExhaust(powered: gas.powered, speed: player.motor?.speed ?? 0, control: step.control)
        let pulling = fullBody == nil && StarterCord.visible(attack: attack.rawValue,
                                                             lower: player.sample.frame, upper: upper.frame)
        guard puff || pulling,
              let hands = rig.assets?.motorAnchors(weapon, lower: player.sample, upper: torsoPose, action: fullBody,
                                                    position: player.position, heading: player.yaw, pitch: pitch,
                                                    yaw: twist, reaction: reaction) else { return }
        if puff { effects.smoke(at: hands.exhaust, weapon: weapon, random: &random) }
        if pulling {
            effects.starterCord = StarterCord(right: hands.right, left: hands.left, player: player.position)
        }
    }

    private mutating func updatePlayer(_ step: CombatStep, _ player: inout TownPlayer, controls: Set<Control>, running: Bool,
                                       collision: TownCollision) {
        let actors = enemies.filter(\.collidable).map(rig.solid)
        if updateFinisher(step, &player, actors: actors, collision: collision) {
            motorEffects(step, player)
            return
        }
        if tryFinish(player) {
            player.moveInCombat(step, actors: actors, collision: collision)
            motorEffects(step, player)
            return
        }
        let changingGait = player.changingGait
        let aiming = tracking
        var input = aiming && target != nil ? controls.subtracting([.left, .right]) : controls
        // Player input 8686–8711 uses the incoming isAiming flag.
        // Braced weapons still permit left/right turning.
        if weapon == .drill && aiming && (!phase.isSwing || entered) {
            drillRow = controls.contains(.forward) ? .drillUp : controls.contains(.backward) ? .drillDown : .light
        }
        if (weapon == .rifle || weapon == .hammer || weapon == .katana || weapon == .drill) &&
            (aiming || phase == .reload) {
            input.subtract([.forward, .backward, .stepLeft, .stepRight])
        }
        let material = player.floorMaterial
        let grounded = player.grounded
        let stance = stance(locked: aiming && target != nil, prior: player.locomotion?.weaponTrack)
        base = player.sample
        player.updateCombat(step, controls: input, running: running && !aiming, stance: stance, health: injury.health,
                            contacts: feet.runStepCount, actors: actors, collision: collision)
        if let motor = player.motor {
            base = motor.torso.sample
            splitBase = motor.legs.weaponTrack == nil && (motor.torso.status != motor.legs.status ||
                        motor.torso.time != motor.legs.time || motor.torso.alpha != motor.legs.alpha)
            if motor.skipFirstContact { feet.skipFirstContact() }
            for event in feet.advance(motor.legs.contact, material: material, wall: motor.wall.material,
                                      grounded: grounded, random: &random) {
                play(.cue(event.cue), at: listenerPlayer, volume: event.gain, pitch: event.pitch)
                noise = event.noise
            }
        }
        let raiseTrace: CombatTrace?
        if phase == .raising && target != nil {
            let trace = CombatTrace(enemies: enemies, collision: collision, body: rig.volume)
            advanceRaise(step, &player, trace: trace)
            raiseTrace = trace
        } else {
            raiseTrace = nil
        }
        // Player_CombatStateUpdate accepts an initial raise only after
        // returning to a walking or stationary upper state, outside both links.
        if phase == .lowered && (changingGait || player.motor?.canReady == false) {
            trigger.clearHistory()
        } else {
            updateWeapon(step, player: &player)
        }
        listenerPlayer = player.position
        motorEffects(step, player)
        targeting(step, &player, controls: controls, collision: collision, raiseTrace: raiseTrace)
    }

    mutating func tick(_ step: CombatStep, player: inout TownPlayer, controls: Set<Control>, running: Bool, collision: TownCollision,
                       camera: CameraPose? = nil) {
        guard step.delta > 0 else { return }
        effects.beam = nil
        effects.starterCord = nil
        if let attack = gasAttack { gas.advance(step.delta, weapon: weapon, attackID: attack.rawValue) }
        listener = camera ?? CameraPose(position: player.position, yaw: player.yaw, pitch: 0)
        listenerPlayer = player.position
        presentationTime += step.frames
        while presentationTime >= 1 {
            presentationTime -= 1
            hitTicks = max(0, hitTicks - 1)
            hurtTicks = max(0, hurtTicks - 1)
        }
        let delta = step.delta
        var hurtCue = false
        if let slot = injury.attacker ?? captor {
            let from = fullBody ?? player.sample
            let heading = enemies[slot].heading - Int((player.yaw * 2048 / .pi).rounded())
            let stage = injury.pin?.stage
            let first = injury.receive(heading: heading, changingGait: player.changingGait)
            let caught = injury.pin?.stage == .landing && stage != .landing
            captor = injury.pin == nil ? nil : captor ?? slot
            if caught { captor = slot }
            if caught || (injury.pin == nil && (first || injury.dead)) {
                if injury.dead { gas = GasWeapon() }
                else { gas.interrupt() }
                actionFrom = from
                actionUpper = torsoPose
                resetAction()
                player.startInjury(carrySpeed: injury.headReaction, collision: collision)
                hurtTicks = 30
            }
            if first {
                // The drain has a cue of its own, still to be ported (RO-11).
                if injury.pin == nil { play(.cue(injury.hurtSound), at: player.position, volume: 32) }
                hurtTicks = 30
                hurtCue = true
            }
        }
        let poll = step.control > 0
        // ReceiveDamage writes 64 before Player_LogicUpdate halves it.
        if hurtCue { noise = 32 }
        else { noise >>= 1 }
        trigger.sample(poll: poll, aimedGun: !weapon.isMelee && phase != .lowered && phase != .lowering)
        let blocked = injury.animation != nil
        let pressed = struggle.sample(StruggleInput.buttons(controls: controls, aim: aim, run: running, action: action),
                                      poll: poll)
        if let cue = injury.advance(delta: delta) {
            play(.cue(cue), at: player.position, volume: 128)
            noise = 64
        }
        if actionBlend >= 1 {
            actionFrom = nil
            actionUpper = nil
        }
        defer {
            effects.advance(step, camera: listener, ownerCount: enemies.count, surface: collision.bloodSurface, random: &random) { i in
                i == -1 ? player.position + [0,1.1,0] : rig.volume(enemies[i]).center
            }
        }
        // Death in a hold does not end it. JACK keeps draining until game over.
        guard !injury.dead || injury.pin?.expired(health: injury.health) == false else { return }
        if injury.pin != nil {
            hold(step, &player, pressed: pressed, collision: collision)
        } else if blocked {
            player.moveDuringInjury(step, carrySpeed: injury.headReaction,
                                    actors: enemies.filter(\.collidable).map(rig.solid), collision: collision)
            motorEffects(step, player)
        } else {
            updatePlayer(step, &player, controls: controls, running: running, collision: collision)
        }
        awake = awake || phase != .lowered || enemies.contains { simd_distance($0.point, player.groundPosition) < 4 }
        for i in enemies.indices {
            random.actor = i
            let hit = advanceEnemy(i, step: step, player: player, collision: collision)
            if let hit {
                injury.contact(random.damageQ12(hit.attack.damage),from: i,sound: hit.sound,attack: hit.attack.rawValue)
                effects.hit(at: hit.point, size: hit.attack.bloodSize, owner: -1, blood: .harry,
                            anchor: player.position + [0,1.1,0],
                            camera: listener, surface: collision.bloodSurface, random: &random)
            }
            emitEnemySounds(i, delta: delta, player: player.position)
            random.actor = nil
        }
    }

    /// Harry's update under a Romper. Weapons and movement wait until he is up.
    private mutating func hold(_ step: CombatStep, _ player: inout TownPlayer, pressed: Bool,
                               collision: TownCollision) {
        guard let slot = captor, case .romper(var jack) = enemies[slot] else { return }
        let point = CombatSpace.native(player.position)
        var placement = PlayerPin.Placement(point: [point.x, point.z], yaw: GroanerMovement.units(player.yaw))
        let outcome = injury.struggle(step, captor: jack.captor(of: placement), placement: &placement, pressed: pressed)
        if outcome.stopsCaptor {
            jack.state.speed = 0
            enemies[slot] = .romper(jack)
        }

        // Each row of the hold links from the pose that the previous one left.
        if let pin = injury.pin, !pin.playback.active, let origin = pin.origin {
            actionFrom = origin
            actionUpper = nil
        }
        if injury.pin == nil { captor = nil }

        player.movePinned(step, to: placement, body: injury.pin?.body ?? .standing,
                          actors: enemies.filter(\.collidable).map(rig.solid), collision: collision)
        listenerPlayer = player.position
    }

    private func body(of player: TownPlayer) -> ActorCylinder {
        if let pin = injury.pin { return .harry(player.position, pinned: pin.body) }
        return .harry(player.position, box: finisher?.box ?? .zero)
    }

    private func view(of player: TownPlayer, step: CombatStep, collision: TownCollision) -> RomperView {
        let point = CombatSpace.native(player.position)
        let harry = RomperTarget(point: point, yaw: GroanerMovement.units(player.yaw),
                                  heading: GroanerMovement.units(player.travelHeading),
                                  speed: GroanerMovement.q(player.speed),
                                  floor: collision.streetSurface([point.x, point.z]).height)
        let free = !injury.dead && injury.protection == nil && !enemies.contains(where: \.leaping)
        return RomperView(player: harry, noise: Int(noise), difficulty: rules.difficulty, canLeap: free, step: step)
    }

    /// The catch and each pulse of the drain wait for Harry's next update.
    private mutating func receive(_ result: Romper.Result, from slot: Int, player: TownPlayer,
                                  collision: TownCollision) {
        if result.contact != nil {
            // Attack 54 does no damage, but Combat_HitApply still draws for it.
            _ = random.damageQ12(RomperGrab.attack.damage)
            injury.grab(from: slot)
        }

        guard let drain = result.drain else { return }

        injury.contact(drain.damage, from: slot, attack: RomperDrain.attack)
        effects.hit(at: CombatSpace.world(drain.point), size: RomperDrain.blood, owner: -1, blood: .romper,
                    anchor: player.position + [0,1.1,0], camera: listener, surface: collision.bloodSurface,
                    random: &random)
    }

    private typealias EnemyHit = (attack: MeleeSweep.Attack, point: SIMD3<Float>, sound: CombatCue)

    // Each slot sees already updated actors to its left. Preserve the
    // order of attack, player contact, then post-motion sound callbacks.
    private mutating func advanceEnemy(_ i: Int, step: CombatStep, player: TownPlayer,
                                       collision: TownCollision) -> EnemyHit? {
        let obstacles: [ActorCylinder] = enemies.indices.compactMap { j in
            j != i && enemies[j].collidable ? rig.solid(enemies[j]) : nil
        }
        func spill(_ layout: BloodLayout, _ point: ParticlePoint, _ heading: Int, _ stream: inout CombatRandom) {
            effects.spill(layout, owner: i, at: point, yaw: heading,
                          surface: collision.bloodSurface, random: &stream)
        }
        let hit: EnemyHit?
        switch enemies[i] {
        case .groaner(var dog):
            // charaGroupFlags[3] admits just one Groaner until landing or interruption.
            let canAttack = !enemies.contains(where: \.leaping) && injury.protection == nil
            let bite = dog.advance(step, towards: player.position, awake: awake, canAttack: canAttack,
                                   collision: collision, random: &random, actors: obstacles, noise: Int(noise),
                                   targeted: target == i || finisher?.slot == i, cylinder: rig.cylinder(dog),
                                   playerCylinder: .harry(player.position, box: finisher?.box ?? .zero),
                                   difficulty: rules.difficulty, spill: spill)
            hit = bite.map { (.bite,$0,.bite) }
            enemies[i] = .groaner(dog)
        case .air(var bird):
            if bird.healthQ12 >= 0 {
                bird.voice.emit(bird.frames.sounds,health: bird.healthQ12) { sample, volume in
                    play(sample,at: bird.position,volume: volume)
                }
            }
            var field = AirField(player,collision: collision,assets: bird.assets,difficulty: rules.difficulty)
            field.others = obstacles
            field.aiming = tracking
            field.aimTime = aimTime
            field.targeted = target == i || finisher?.slot == i
            field.canAttack = injury.protection == nil
            field.noise = Int(noise)
            field.box = finisher?.box ?? .zero
            if let contact = bird.advance(field, delta: step.delta, random: &random, spill: spill),
               let point = contact.hit.contacts.first?.point {
                hit = (contact.kind.attack,point,contact.kind == .scratch ? .bite : .beak)
            } else { hit = nil }
            enemies[i] = .air(bird)
        case .creeper(var actor):
            let available = injury.protection == nil && !enemies.contains(where: \.leaping)
            let origin = actor.positionQ12
            let result = actor.advance(step, player: CombatSpace.native(player.position),
                                       box: finisher?.box ?? .zero, noise: Int(noise), canAttack: available,
                                       targeted: target == i || finisher?.slot == i,
                                       collision: collision, others: obstacles, pending: &pendingReplies,
                                       random: &random, spill: spill)
            if let signal = result.signal {
                for j in enemies.indices where j != i {
                    guard case .creeper(var other) = enemies[j] else { continue }
                    other.state.listen(signal,offset: other.positionQ12 &- origin,pending: &pendingReplies)
                    enemies[j] = .creeper(other)
                }
            }
            if let cue = result.cue { play(.cue(cue),at: CombatSpace.world(origin),volume: 128) }
            hit = result.contact.map { (CreeperBite.attack,$0,.beak) }
            enemies[i] = .creeper(actor)
        case .romper(var jack):
            let result = jack.advance(view(of: player, step: step, collision: collision), harry: body(of: player),
                                      held: injury.held, collision: collision, others: obstacles,
                                      targeted: target == i || finisher?.slot == i, random: &random, spill: spill)
            receive(result, from: i, player: player, collision: collision)
            hit = nil
            enemies[i] = .romper(jack)
        case .scratcher(var actor):
            let available = injury.protection == nil && !enemies.contains(where: \.leaping)
            let contact = actor.advance(step, player: CombatSpace.native(player.position),
                                        box: finisher?.box ?? .zero, canAttack: available,
                                        targeted: target == i || finisher?.slot == i,
                                        collision: collision, others: obstacles, random: &random, spill: spill)
            hit = contact.map { ($0.kind.attack, $0.point, $0.kind == .ground ? .bite : .beak) }
            enemies[i] = .scratcher(actor)
        }
        return hit
    }

    private mutating func emitEnemySounds(_ i: Int, delta: Int, player: SIMD3<Float>) {
        if case .groaner(var dog) = enemies[i] {
            let point = dog.position
            dog.audio(delta: delta, random: &random) { cue, volume, pitch in
                sounds.append(CombatSound(.cue(cue), at: point, volume: volume,
                                          pitch: pitch, player: listenerPlayer, camera: listener))
            }
            enemies[i] = .groaner(dog)
        } else if case .scratcher(var actor) = enemies[i] {
            let point = actor.position
            actor.audio(delta: delta, player: CombatSpace.native(player), random: &random) { cue, volume, pitch in
                sounds.append(CombatSound(.cue(cue), at: point, volume: volume,
                                          pitch: pitch, player: listenerPlayer, camera: listener))
            }
            enemies[i] = .scratcher(actor)
        }
    }
}
