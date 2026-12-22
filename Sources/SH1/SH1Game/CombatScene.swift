import Foundation
import SHCore
import SH1Assets
import simd

package enum CombatKey: Sendable {
    case select(Weapon), aim, attack, reload
}

package struct CombatStatus: Equatable, Sendable {
    package let weapon: Weapon
    package let rounds: Int?
    package let hp, enemies: Int
    package let reloading, hit, hurt: Bool
}

extension Weapon {
    var capacity: Int {
        switch self {
        case .handgun: 15
        case .shotgun: 6
        case .pipe: 0
        }
    }
}

/// Player_Controller samples once per nonzero player update. The two
/// decisions survive one more poll. Aimed firearms bypass the filter.
struct AttackHistory: Sendable {
    enum Choice: Sendable { case tap, hold, fire }
    private(set) var held = 0
    private(set) var attacking = 0
    private(set) var shooting = 0

    mutating func poll(down: Bool, aimedGun: Bool) -> Choice? {
        if aimedGun {
            // The PAL action mask (Cross) shifts out on the next melee poll.
            shooting = down ? 1 << 14 : 0
            attacking = shooting
            return down ? .fire : nil
        }
        held = (held << 1 & 31) | (down ? 1 : 0)
        attacking = (attacking << 1 & 3) | (held & 15 == 15 ? 1 : 0)
        shooting = (shooting << 1 & 3) | (held != 0 && held & 17 == 0 ? 1 : 0)
        if shooting != 0 { held = 0 }
        if attacking != 0 { return .hold }
        return shooting != 0 ? .tap : nil
    }
}

/// Combat Test lets Space raise a weapon and attack with one press.
/// Keep that request through the raise, but never queue a second swing
/// outside the key window. A tap between samples gets one held sample.
private struct CombatTrigger: Sendable {
    private var history = AttackHistory()
    private var unpolled = false
    private var down = false
    private var queued = false
    private var buffered: AttackHistory.Choice?
    private(set) var pulse: AttackHistory.Choice?
    var requested: Bool { queued || down }
    var choice: AttackHistory.Choice? { buffered ?? pulse }

    mutating func set(_ pressed: Bool, queue: Bool) {
        if pressed && !down {
            unpolled = true
            if queue { queued = true }
        }
        down = pressed
    }

    mutating func sample(poll: Bool, aimedGun: Bool) {
        pulse = nil
        guard poll else { return }
        pulse = history.poll(down: down || unpolled, aimedGun: aimedGun)
        unpolled = false
        if queued && buffered == nil { buffered = pulse }
    }

    mutating func consume() {
        buffered = nil
        queued = false
    }

    mutating func clearHistory() {
        consume()
        unpolled = false
        pulse = nil
        history = AttackHistory()
    }
}

/// AimTargetLockSwitch on the player update clock. The angle to the
/// target and Harry's body yaw are distinct, in 4096 units per turn.
struct AimSwitch: Sendable {
    enum Stage { case turning, locked, attack, fire, lost }

    private(set) var stage = Stage.turning
    private(set) var body, aim: Int
    private(set) var key: Int
    private var updates = 0
    private var linked = false
    private var time = 0
    private let rate: Int
    private let throughAttack: Bool

    init(body: Int, aim: Int, weapon: Weapon, throughAttack: Bool, key: Int = 592) {
        self.body = body & 4095
        self.aim = aim & 4095
        self.key = key
        self.throughAttack = throughAttack
        rate = weapon == .handgun ? 40 : 30
    }

    // Math_ShortestAngleGet chooses the opposite sign on an exact half turn.
    private func difference(_ from: Int, _ to: Int) -> Int {
        let d = to - from
        return abs(d) < 2048 ? d : d - d.signum() * 4096
    }

    private mutating func steer(to target: Int, extra: Bool, delta: Int) -> Bool {
        let offset = difference(body, target)
        if extra {
            let error = difference(aim, target)
            if abs(error) <= 128 {
                aim = (body + max(-384, min(384, offset))) & 4095
                return true
            }
            // The sign is applied before the arithmetic shift.
            aim = (aim + ((error.signum() * min(4095, 15 * delta)) >> 4)) & 4095
        } else {
            if (linked && key == 592) || abs(offset) < 128 {
                body = target
                aim = target
                return true
            }
            aim = body
            let speed = min(4095, (12 + 3 * updates) * delta)
            body = (body + ((offset.signum() * speed) >> 4)) & 4095
        }
        return false
    }

    // Player_UpperBodyMainUpdate reads the previous key. Only then does
    // Player_AnimUpdate run the blend (100/s) or advance the active row.
    mutating func step(target: Int?, extra: Bool, delta: Int) {
        guard delta > 0, stage != .lost, stage != .fire else { return }
        if stage == .attack {
            if key == 594 {
                stage = .fire
            } else {
                time += 100 * delta
                if time >= 4096 { key = 594 }
            }
            return
        }
        guard let target else { stage = .lost; return }
        updates += 1
        if stage == .turning, steer(to: target & 4095, extra: extra, delta: delta), key == 592 {
            stage = throughAttack ? .attack : .locked
        }
        if !linked {
            time += 100 * delta
            if time >= 4096 {
                linked = true
                time = 0
                key = 582
            }
        } else {
            time = min(10 * 4096, time + rate * delta)
            key = 582 + (time >> 12)
        }
        if stage == .attack { time = 0 }
    }

    var ready: Bool { stage == .locked && linked && key == 592 }

    mutating func requestAttack() {
        stage = .attack
        time = 0
    }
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
    package enum Sound: Sendable { case attack(Weapon), reload(Weapon) }
    package var sound: Sound?
    package var impact: Weapon?
    package struct SpatialCue: Sendable {
        package let cue: CombatCue
        package let position: SIMD3<Float>
        package let volume: Float
        package let fine: Int
    }
    package var spatial: [SpatialCue] = []
    private var audioRandom = ShotSpread()
    package private(set) var effects = CombatEffects()
    private let rig: CombatRig
    private var spread = ShotSpread()
    private var behavior = ShotSpread()
    private(set) var target: Int?
    private var switching: AimSwitch?
    private var attackEntryKey = 592
    private var flexTicks = 0
    private var initialPitch: Float = 0
    package private(set) var twist: Float = 0
    var aimRules = AimRules()
    private var targetPitch = 1024
    private var lastPlayerPosition: SIMD3<Float>?
    private var lastEnemyPosition: SIMD3<Float>?
    private var action: CombatClip?
    private var actionTicks = 0
    private var finisher: Int?
    package var fullBody: PoseSample? { action?.pose(actionTicks) }
    package var reacting: Bool { action != nil && finisher == nil }
    private var aimTicks = 0
    private var previousHand: SIMD3<Float>?
    private var pipeSwing = PipeSwing()
    private var previousFoot: MeleeLine?
    package private(set) var dogs: [Groaner]
    package private(set) var weapon = Weapon.handgun
    package private(set) var pitch: Float = 0
    private(set) var phase = Phase.lowered
    private var healthQ12 = 100 * 4096
    var hp: Int { (healthQ12 + 4095) >> 12 }
    private var magazines = Weapon.allCases.map { $0.capacity }
    private var ticks = 0
    private var awake = false
    private(set) var noise: UInt8 = 0
    private var stepRandom = ShotSpread()
    private var noiseClock = 0
    private var aim = false
    private var trigger = CombatTrigger()
    private var chain = false
    private var reload = false
    private var gunFired = false
    private var hitTicks = 0
    private var hurtTicks = 0
    private var deathTicks = 0
    private var selection: Weapon?
    private var rounds: Int {
        get { magazines[weapon.rawValue] }
        set { magazines[weapon.rawValue] = newValue }
    }

    init(collision: TownCollision, rig: CombatRig, spawns: [SIMD2<Float>] = [[-5.5,-146], [-8,-143]],
         stats: GroanerStats? = nil) {
        self.rig = rig
        var random = ShotSpread()
        dogs = spawns.map { Groaner($0, collision: collision, stats: stats ?? GroanerStats(random: &random)) }
        behavior = random
    }

    package var status: CombatStatus {
        CombatStatus(weapon: weapon, rounds: weapon == .pipe ? nil : rounds, hp: hp,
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
        case .firing: return CombatClip(594...604, pistol ? 25 : 22)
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
    package var fall: PoseSample? { hp == 0 ? CombatClip(678...713, 10).pose(deathTicks) : nil }

    mutating func key(_ key: CombatKey, down: Bool) {
        switch key {
        case .select(let value):
            if down { selection = value }
        case .aim: aim = down
        case .attack:
            trigger.set(down, queue: action == nil && phase != .swing)
        case .reload:
            if down { reload = true }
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
        chain = false
        ticks = 0
        gunFired = false
        pipeSwing = PipeSwing()
        previousFoot = nil
        if next != .firing && next != .priming { aimTicks = 0 }
    }

    private mutating func updateWeapon() {
        // SteelPipe tap accepts a second press during keys 642...647.
        // Transfer at 648, resetting the hit latch for the second arc.
        if phase == .swing && trigger.pulse != nil && (642..<648).contains(upper.frame) { chain = true }
        ticks += 1
        if phase == .swing && chain && upper.frame >= 648 {
            enter(.followThrough)
            return
        }
        if phase == .reload && ticks == clip.tick(atOffset: weapon == .handgun ? 37 : 23) {
            // Key 605 + field_9, reached at 30 or 17 frames per second.
            sound = .reload(weapon)
        }
        if let strike = phase.strike, ticks == clip.tick(atOffset: strike.window.lowerBound) {
            noise = 64
            sound = .attack(weapon)
        }
        let entryKey = phase == .firing ? 604 : (phase == .reload ? 588 : 592)
        switch phase {
        case .switching, .priming: return
        case .lowered, .aiming: break
        case .lowering:
            guard ticks >= clip.duration || trigger.requested || aim || reload || selection != nil else { return }
            enter(.lowered)
        default:
            guard ticks >= clip.duration else { return }
            if phase == .raising && weapon != .pipe { enter(.extending); return }
            if phase == .reload { rounds = weapon.capacity }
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
        if (reload || (wantsAttack && rounds == 0)) && rounds < weapon.capacity {
            reload = false
            enter(.reload)
            return
        }
        reload = false
        if !aim && !wantsAttack {
            if phase != .lowered { enter(.lowering) }
        } else if phase == .lowered {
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

    private var switchPoll: Bool {
        ticks > 0 && (ticks * 25) / 120 != ((ticks - 1) * 25) / 120
    }

    private mutating func advanceSwitch(_ player: inout TownPlayer, origin: SIMD3<Float>,
                                        turn: Int, trace: CombatTrace) {
        // Sample nominal PAL decisions on the 120 Hz clock. Only the
        // adapter fixes the delta. The state machine accepts captured steps.
        guard switchPoll, var state = switching else { return }
        let bearing = target.flatMap { trace.bodies[$0] }.map {
            let direction = SIMD2($0.center.x, $0.center.z) - player.groundPosition
            return Int((direction.yaw * 2048 / .pi).rounded())
        }
        let wasReady = state.ready
        let priorKey = state.key
        state.step(target: bearing, extra: aimRules.extraAutoAiming, delta: 164)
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
            // hand by one nominal PAL update on the same tick.
            ticks = 5
        case .locked where state.ready && priorKey == 592:
            // A held turn is polled in AimTargetLock on the following
            // update. CombatStateUpdate can accept fire on this one.
            if trigger.requested && rounds > 0 {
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

    private mutating func targeting(_ player: inout TownPlayer, controls: Set<Control>, collision: TownCollision) {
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
            advanceSwitch(&player, origin: origin, turn: turn, trace: trace)
        } else {
            updateLock(player, origin: origin, turn: turn, trace: trace)
        }
        var incline: Float = 0
        var swivel: Float = 0
        if let i = target, let body = trace.bodies[i] {
            let delta = body.center - origin
            let direction = SIMD2(body.center.x,body.center.z) - player.groundPosition
            if switching == nil && (!aimRules.extraAutoAiming || weapon == .pipe) {
                player.aim(at: direction)
            }
            if weapon != .pipe && simd_length_squared(delta) > 1e-8 {
                let bearing = switching.flatMap { $0.stage == .attack ? nil : Float($0.aim) * .pi / 2048 } ?? direction.yaw
                swivel = (bearing - player.yaw).wrapped.clamped(-.pi*0.1875 ... .pi*0.1875)
                incline = (Float(targetPitch - 1024) * .pi / 2048).clamped(-.pi*0.3125 ... .pi*0.3125)
            }
        }
        // player_control.c combat flex constants, sampled on the 120 Hz clock.
        let frame = flexTicks * 25 / 120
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
        flexTicks = min(120, flexTicks + 1)
        let grip = rig.grip(player, weapon, overlay, pitch, twist)
        let hand = weapon == .pipe ? grip.hand : GunRay.joint(grip.hand)
        // Preserve the actual sample at the last player poll. Intermediate
        // locomotion and presentation ticks must not move the ray origin.
        if switching == nil || ticks == 0 || switchPoll { previousHand = hand }
        if phase == .aiming && target != nil { aimTicks += 1 }
        if effects.flash != nil { effects.follow(grip.tip) }
        guard !gunFired else { return }
        if phase == .firing {
            rounds -= 1
            sound = .attack(weapon)
            let lock = target.map { AimLock(index: $0, pitch: targetPitch) }
            let ray = trace.gunRay(from: origin, hand: hand, yaw: player.yaw, lock: lock, rules: aimRules)
            noise = 200
            let flash = GunRay(origin: origin, yaw: ray.yaw, pitch: min(1664, max(384, targetPitch)))
            effects.shoot(at: grip.tip, direction: flash.direction(), shotgun: weapon == .shotgun)
            let distance = target.map { simd_distance(player.position,dogs[$0].position) }
            let hits = spread.fire(weapon: weapon, ray: ray, ticks: aimTicks, distance: distance, trace: trace,
                                   dark: aimRules.dark, fallen: target.map { trace.flagged.contains($0) } ?? false)
            // Combat_HitApply accumulates every pellet before the enemy
            // update consumes damage once. Neither gun adds a push vector.
            var damage = Array(repeating: 0, count: dogs.count)
            for hit in hits {
                damage[hit.index] += hit.damage
                effects.hit(at: hit.point, size: weapon == .shotgun ? 2 : 3,
                            owner: hit.index, anchor: trace.bodies[hit.index]?.center ?? hit.point,
                            ground: collision.ground)
                impact = weapon
                hitTicks = 22
            }
            for i in dogs.indices where damage[i] > 0 {
                dogs[i].hit(damageQ12: damage[i], heading: player.yaw)
            }
            gunFired = true
        } else if let strike = phase.strike,
                  let hit = pipeSwing.advance(strike, offset: upper.frame - clip.keys.lowerBound,
                                              player: player.position, hand: grip.hand, tip: grip.tip, trace: trace) {
            for contact in hit.contacts {
                let i = contact.index
                guard let body = trace.bodies[i] else { continue }
                let multiplier = dogs[i].hasDetectedPlayer ? 1 : 4
                dogs[i].hit(damageQ12: spread.damageQ12(strike.damage) * multiplier,
                            heading: player.yaw, impulse: hit.impulse)
                effects.hit(at: contact.point, size: strike == .heavy ? 4 : 3, owner: i,
                            anchor: body.center, ground: collision.ground)
            }
            impact = weapon
            hitTicks = 22
        }
    }

    // PAL MAP0_S00 status_2 210...213, matched to the active (odd)
    // playback entry by func_8007FB94. The attacker's yaw is relative to Harry.
    static func reaction(_ heading: Float) -> CombatClip {
        let angle = heading.wrapped
        if angle >= .pi / 4 && angle < 3 * .pi / 4 { return CombatClip(777...789, 15) }
        if angle >= 3 * .pi / 4 || angle < -3 * .pi / 4 { return CombatClip(718...732, 15) }
        if angle >= -3 * .pi / 4 && angle < -.pi / 4 { return CombatClip(758...770, 15) }
        return CombatClip(737...751, 15)
    }

    private mutating func startAction(_ clip: CombatClip, victim: Int? = nil) {
        enter(.lowered)
        action = clip
        actionTicks = 0
        finisher = victim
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
        startAction(move.clip, victim: move.slot)
        return true
    }

    private mutating func updatePlayer(_ player: inout TownPlayer, controls: Set<Control>, running: Bool,
                                       collision: TownCollision) {
        if let clip = action {
            actionTicks += 1
            if actionTicks < clip.duration {
                if let i = finisher, dogs[i].hp > 0 {
                    let body = rig.body(dogs[i])
                    let delta = SIMD2(body.center.x, body.center.z) - player.groundPosition
                    player.aim(at: delta, limit: 8.5 * .pi / 180 * 25 / 120)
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
                        spatial.append(SpatialCue(cue: .finish, position: body.center, volume: 0.75, fine: 0))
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
            updateWeapon()
        }
        let aiming = phase != .lowered && phase != .lowering && phase != .reload
        let input = aiming && target != nil ? controls.subtracting([.left, .right]) : controls
        let previous = player.sample.frame
        player.update(1 / 120, controls: input, running: running && !aiming, collision: collision)
        footstep(player, previous: previous)
        for dog in dogs where dog.collidable {
            player.resolveContact(with: rig.cylinder(dog), collision: collision)
        }
        targeting(&player, controls: controls, collision: collision)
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
        let fine = (pitch * 5 / 127) * 128 + (pitch > 0 ? pitch * 5 % 127 : 127 - abs(pitch * 5) % 127)
        spatial.append(SpatialCue(cue: .concrete, position: player.position,
                                  volume: running ? 0.5 : (quiet ? 24.0/256 : 0.25), fine: fine))
    }

    mutating func tick(player: inout TownPlayer, controls: Set<Control>, running: Bool, collision: TownCollision) {
        effects.advance(ground: collision.ground) { i in
            i == -1 ? player.position + [0,1.1,0] : rig.body(dogs[i]).center
        }
        hitTicks = max(0, hitTicks - 1)
        hurtTicks = max(0, hurtTicks - 1)
        guard hp > 0 else {
            if deathTicks < 35 * 12 { deathTicks += 1 }
            if deathTicks == 12 * 12 || deathTicks == 32 * 12 {
                spatial.append(SpatialCue(cue: deathTicks == 144 ? .collapse : .ground,
                                          position: player.position, volume: 0.5, fine: 0))
            }
            return
        }
        noiseClock += 25
        let poll = noiseClock >= 120
        if poll {
            noiseClock -= 120
            noise >>= 1
        }
        trigger.sample(poll: poll, aimedGun: weapon != .pipe && phase != .lowered && phase != .lowering)
        updatePlayer(&player, controls: controls, running: running, collision: collision)
        awake = awake || phase != .lowered || dogs.contains { simd_distance($0.point, player.groundPosition) < 4 }
        for i in dogs.indices {
            // charaGroupFlags[3] admits just one Groaner until landing or interruption.
            let canAttack = !dogs.contains { $0.attacking } && !reacting && hp > 0
            let obstacles: [ActorCylinder] = dogs[i].planning ? dogs.indices.compactMap { j in
                j != i && dogs[j].collidable ? rig.cylinder(dogs[j]) : nil
            } : []
            dogs[i].advance(towards: player.position, awake: awake, canAttack: canAttack,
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
            dogs[i].audio(random: &audioRandom) { cue, volume, fine in
                spatial.append(SpatialCue(cue: cue, position: point, volume: volume, fine: fine))
            }
            guard dogs[i].phase == .leap else { continue }
            let cylinder = rig.cylinder(dogs[i])
            if let bite = dogs[i].bite(player: player.position, cylinder: cylinder, collision: collision) {
                effects.hit(at: bite, size: 2, owner: -1, anchor: player.position + [0,1.1,0], ground: collision.ground)
                // Player damage processing doubles the rolled amount on MAP0_S00.
                healthQ12 = max(0, healthQ12 - 2 * spread.damageQ12(10))
                spatial.append(SpatialCue(cue: .bite, position: player.position, volume: 0.125, fine: 0))
                noise = 64
                startAction(Self.reaction(dogs[i].yaw - player.yaw))
                player.stage(.idle, seconds: 0, collision: collision)
                hurtTicks = 30
            }
        }
    }
}
