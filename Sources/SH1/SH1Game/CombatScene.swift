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

/// Isolated practice encounter. The story dispatcher has no rows in this mode.
package struct CombatScene: Sendable {
    enum Phase {
        case lowered, raising, extending, aiming, switching, lowering, firing, swing, followThrough, heavy, reload

        var strike: ClosedRange<Int>? {
            switch self {
            case .swing: 7...11
            case .followThrough: 5...8
            case .heavy: 12...18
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
    private var previousLine: MeleeLine?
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
    private var attack = false
    private var queued = false
    private var chain = false
    private var reload = false
    private var held = 0
    private var connected = false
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
        case .extending, .switching: return CombatClip(582...592, pistol ? 40 : 30)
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
            if down && !attack && action == nil && phase != .swing { queued = true }
            if !down && attack && phase == .swing && (642..<648).contains(upper.frame) { chain = true }
            attack = down
            if !down { held = 0 }
        case .reload:
            if down { reload = true }
        }
    }

    mutating func stop() {
        aim = false
        attack = false
        queued = false
        reload = false
        chain = false
        selection = nil
        held = 0
    }

    private mutating func enter(_ next: Phase) {
        phase = next
        chain = false
        ticks = 0
        connected = false
        previousLine = nil
        if next != .firing { aimTicks = 0 }
    }

    private mutating func updateWeapon() {
        if attack { held += 1 }
        // SteelPipe tap accepts a second press during keys 642...647.
        // Transfer at 648, resetting the hit latch for the second arc.
        if phase == .swing && held >= 20 && (642..<648).contains(upper.frame) { chain = true }
        ticks += 1
        if phase == .swing && chain && upper.frame >= 648 {
            enter(.followThrough)
            return
        }
        if phase == .reload && ticks == clip.tick(atOffset: weapon == .handgun ? 37 : 23) {
            // Key 605 + field_9, reached at 30 or 17 frames per second.
            sound = .reload(weapon)
        }
        if let strike = phase.strike, ticks == clip.tick(atOffset: strike.lowerBound) {
            noise = 64
            sound = .attack(weapon)
        }
        switch phase {
        case .lowered, .aiming: break
        case .lowering:
            guard ticks >= clip.duration || queued || aim || reload || selection != nil else { return }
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
        let wantsAttack = attack || queued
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
            // The original input history tests four consecutive held bits.
            // Approximate four 25 Hz polls on our fixed simulation clock.
            if weapon == .pipe && attack && held < 20 { return }
            queued = false
            if weapon == .pipe {
                enter(attack ? .heavy : .swing)
            } else {
                enter(.firing)
            }
        }
    }

    private mutating func updateLock(_ player: TownPlayer, origin: SIMD3<Float>,
                                     turn: Int, trace: CombatTrace) {
        let oldTarget = target
        if let target, trace.bodies[target] == nil {
            self.target = nil
            if phase == .switching {
                queued = false
                enter(.aiming)
            }
        }
        let startsAttack = ticks == 0 && (phase == .firing || phase.strike != nil)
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
                if lock != nil { enter(.switching) }
                target = lock?.index
            case .nearest where phase == .firing && lock != nil && lock?.index != target:
                // PlayerFlag_Unk9 carries an attack through the switch.
                // Neither a round nor an attack sound is due on this tick.
                queued = true
                enter(.switching)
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
        updateLock(player, origin: origin, turn: Int(controls.axis(.right, .left)), trace: trace)
        let grip = rig.grip(player, weapon, overlay, pitch, twist)
        var incline: Float = 0
        var swivel: Float = 0
        var aim = SIMD3<Float>(sin(player.yaw), 0, -cos(player.yaw))
        if let i = target, let body = trace.bodies[i] {
            let delta = body.center - origin
            let direction = SIMD2(body.center.x,body.center.z) - player.groundPosition
            let error = abs((direction.yaw - player.yaw).wrapped)
            if phase == .switching {
                // AimTargetLockSwitch persists outside the acquisition cone.
                let speed = Float(12 + 3 * (1 + ticks * 25 / 120))
                let step = min(4095, speed * 4096 / 25) * .pi / 2048 / 16 * 25 / 120
                player.aim(at: direction, limit: error < .pi / 16 ? .pi : step)
            } else {
                player.aim(at: direction)
            }
            if weapon != .pipe && simd_length_squared(delta) > 1e-8 {
                swivel = (direction.yaw - player.yaw).wrapped.clamped(-.pi*0.1875 ... .pi*0.1875)
                aim = simd_normalize(delta)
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
        previousHand = grip.hand
        if phase == .aiming && target != nil { aimTicks += 1 }
        if effects.flash != nil { effects.follow(grip.tip) }
        guard !connected else { return }
        if phase == .firing {
            rounds -= 1
            sound = .attack(weapon)
            // The alternate firing search refines the shot direction only.
            // It does not replace the persistent lock or the torso pitch.
            if !aimRules.extraAutoAiming, let target,
               let base = trace.lock(from: origin, yaw: player.yaw, previous: target,
                                     search: aimRules.sustained),
               let shot = trace.refine(base.index, from: origin), let victim = trace.bodies[shot.index] {
                let yaw = SIMD2(victim.center.x - origin.x, victim.center.z - origin.z).yaw
                let elevation = Float(shot.pitch - 1024) * .pi / 2048
                aim = [sin(yaw) * cos(elevation), sin(elevation), -cos(yaw) * cos(elevation)]
            }
            noise = 200
            effects.shoot(at: grip.tip, direction: aim, shotgun: weapon == .shotgun)
            let distance = target.map { simd_distance(player.position,dogs[$0].position) }
            let hits = spread.fire(weapon: weapon, aim: aim, ticks: aimTicks, distance: distance,
                                   trace: trace, from: origin)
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
            connected = true
        } else if let window = phase.strike, window.contains(upper.frame - clip.keys.lowerBound) {
            let line = MeleeLine(hand: grip.hand, direction: simd_normalize(grip.tip - grip.hand))
            for (i, body) in trace.bodies.enumerated() {
                guard let body, let point = line.strike(body, previous: previousLine, attack: phase == .heavy ? .heavy : .pipe),
                      !collision.obstructed(from: grip.hand, to: point) else { continue }
                // prevTip is never written in Combat_HitApply. The pipe
                // pushes from the previous hand to the current endpoint.
                let swing = line.hand + line.direction - (previousLine?.hand ?? line.hand)
                let impulse = simd_length_squared(swing) > 0 ? simd_normalize(swing) : .zero
                let baseDamage = phase == .heavy ? 90 : phase == .followThrough ? 50 : 70
                let multiplier = dogs[i].hasDetectedPlayer ? 1 : 4
                dogs[i].hit(damageQ12: spread.damageQ12(baseDamage) * multiplier,
                            heading: player.yaw, impulse: impulse)
                effects.hit(at: point, size: phase == .heavy ? 4 : 3, owner: i, anchor: body.center, ground: collision.ground)
                impact = weapon
                hitTicks = 22
                connected = true
            }
            previousLine = line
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
        queued = false
        held = 0
    }

    private mutating func tryFinish(_ player: TownPlayer) -> Bool {
        guard queued, phase == .lowered || phase == .aiming,
              let move = FinishingMove.select(from: player.position, yaw: player.yaw,
                                              changingGait: player.changingGait,
                                              aimedGun: weapon != .pipe && (aim || phase == .aiming),
                                              held: attack, dogs: dogs, body: rig.body) else { return false }
        if attack && held + 1 < 20 { held += 1; return true }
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
                        defer { previousLine = line }
                        guard let point = line.strike(body, previous: previousLine, attack: stomp ? .stomp : .kick),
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
            queued = false
            held = 0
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
        if noiseClock >= 120 {
            noiseClock -= 120
            noise >>= 1
        }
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
