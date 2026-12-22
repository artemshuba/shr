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
        case lowered, raising, extending, aiming, lowering, firing, swing, heavy, reload

        var strike: ClosedRange<Int>? {
            switch self {
            case .swing: 7...11
            case .heavy: 12...18
            default: nil
            }
        }
    }
    package enum Sound: Sendable { case attack(Weapon), reload(Weapon) }
    package var sound: Sound?
    package var impact: Weapon?
    package private(set) var effects = CombatEffects()
    private let rig: CombatRig
    private var spread = ShotSpread()
    private var target: Int?
    private var aimTicks = 0
    private var previousHand: SIMD3<Float>?
    private var previousPipe: PipeLine?
    package private(set) var dogs: [Groaner]
    package private(set) var weapon = Weapon.handgun
    package private(set) var pitch: Float = 0
    private(set) var phase = Phase.lowered
    private var healthQ12 = 100 * 4096
    var hp: Int { (healthQ12 + 4095) >> 12 }
    private var magazines = Weapon.allCases.map { $0.capacity }
    private var ticks = 0
    private var awake = false
    private var aim = false
    private var attack = false
    private var queued = false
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

    init(collision: TownCollision, rig: CombatRig, spawns: [SIMD2<Float>] = [[-5.5,-146], [-8,-143]]) {
        self.rig = rig
        dogs = spawns.map { Groaner($0, collision: collision) }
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
        case .extending: return CombatClip(582...592, pistol ? 40 : 30)
        case .aiming: return weapon == .pipe ? CombatClip(579...579, 1) : CombatClip(592...592, 1)
        case .lowering:
            if weapon == .pipe { return CombatClip(568...579, 40) }
            return CombatClip(570...592, pistol ? 30 : 20)
        case .firing: return CombatClip(594...604, pistol ? 25 : 22)
        case .reload: return pistol ? CombatClip(605...658, 30) : CombatClip(605...641, 17)
        case .swing: return CombatClip(637...659, 20)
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
    package var fall: PoseSample? { hp == 0 ? CombatClip(418...456, 20).pose(deathTicks) : nil }

    mutating func key(_ key: CombatKey, down: Bool) {
        switch key {
        case .select(let value):
            if down { selection = value }
        case .aim: aim = down
        case .attack:
            if down && !attack { queued = true }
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
        selection = nil
        held = 0
    }

    private mutating func enter(_ next: Phase) {
        phase = next
        ticks = 0
        connected = false
        previousPipe = nil
        if next != .firing { aimTicks = 0 }
    }

    private mutating func updateWeapon() {
        if attack { held += 1 }
        ticks += 1
        if phase == .reload && ticks == clip.tick(atOffset: weapon == .handgun ? 37 : 23) {
            // Key 605 + field_9, reached at 30 or 17 frames per second.
            sound = .reload(weapon)
        }
        if let strike = phase.strike, ticks == clip.tick(atOffset: strike.lowerBound) {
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
                rounds -= 1
                enter(.firing)
                sound = .attack(weapon)
            }
        }
    }

    private mutating func targeting(_ player: inout TownPlayer, controls: Set<Control>, collision: TownCollision) {
        let aiming = phase != .lowered && phase != .lowering && phase != .reload
        guard aiming else {
            target = nil
            previousHand = nil
            pitch = 0
            return
        }
        let trace = CombatTrace(bodies: dogs.map { $0.hp > 0 ? rig.body($0) : nil }, collision: collision)
        let grip = rig.grip(player, weapon, overlay, pitch)
        // The original passes the last stored attack position to the gun trace.
        let origin = previousHand ?? grip.hand
        let manual = controls.contains(.left) || controls.contains(.right)
        target = manual ? nil : trace.lock(from: origin, yaw: player.yaw, previous: target)
        var incline: Float = 0
        var aim = SIMD3<Float>(sin(player.yaw), 0, -cos(player.yaw))
        if let i = target, let body = trace.bodies[i] {
            let delta = body.center - origin
            player.aim(at: SIMD2(body.center.x - player.position.x, body.center.z - player.position.z))
            if weapon != .pipe && simd_length_squared(delta) > 1e-8 {
                aim = simd_normalize(delta)
                incline = atan2(aim.y,simd_length(SIMD2(aim.x,aim.z))).clamped(-.pi*0.3125 ... .pi*0.3125)
            }
        }
        pitch += (incline - pitch) * 0.12
        previousHand = grip.hand
        if phase == .aiming && target != nil { aimTicks += 1 }
        if effects.flash != nil { effects.follow(grip.tip) }
        guard !connected else { return }
        if phase == .firing {
            effects.shoot(at: grip.tip, direction: aim, shotgun: weapon == .shotgun)
            let distance = target.map { simd_distance(player.position,dogs[$0].position) }
            let hits = spread.fire(weapon: weapon, aim: aim, ticks: aimTicks, distance: distance,
                                   trace: trace, from: origin)
            for hit in hits {
                dogs[hit.index].hit(damageQ12: hit.damage)
                effects.hit(at: hit.point, size: weapon == .shotgun ? 2 : 3,
                            owner: hit.index, anchor: trace.bodies[hit.index]?.center ?? hit.point)
                impact = weapon
                hitTicks = 22
            }
            connected = true
        } else if let window = phase.strike, window.contains(upper.frame - clip.keys.lowerBound) {
            let line = PipeLine(hand: grip.hand, direction: simd_normalize(grip.tip - grip.hand))
            for (i, body) in trace.bodies.enumerated() {
                guard let body, let point = line.strike(body, previous: previousPipe, heavy: phase == .heavy),
                      !collision.obstructed(from: grip.hand, to: point) else { continue }
                dogs[i].hit(damageQ12: spread.damageQ12(phase == .swing ? 70 : 90))
                effects.hit(at: point, size: phase == .swing ? 3 : 4, owner: i, anchor: body.center)
                impact = weapon
                hitTicks = 22
                connected = true
            }
            previousPipe = line
        }
    }

    mutating func tick(player: inout TownPlayer, controls: Set<Control>, running: Bool, collision: TownCollision) {
        effects.advance { i in
            i == -1 ? player.position + [0,0.65,0] : rig.body(dogs[i]).center
        }
        hitTicks = max(0, hitTicks - 1)
        hurtTicks = max(0, hurtTicks - 1)
        guard hp > 0 else { deathTicks += 1; return }
        updateWeapon()
        let aiming = phase != .lowered && phase != .lowering && phase != .reload
        player.update(1 / 120, controls: controls, running: running && !aiming, collision: collision)
        targeting(&player, controls: controls, collision: collision)
        let origin = player.groundPosition
        awake = awake || aiming || dogs.contains { simd_distance($0.point, origin) < 4 }
        for i in dogs.indices {
            var separation = SIMD2<Float>.zero
            for j in dogs.indices where j != i && dogs[j].hp > 0 {
                let delta = dogs[i].point - dogs[j].point
                let length = simd_length(delta)
                if length > 0 && length < 0.85 { separation += delta * ((0.85 - length) * 6 / length) }
            }
            let damage = dogs[i].advance(towards: origin, awake: awake, separation: separation, collision: collision)
            if damage > 0 {
                let bite = player.position + [0,0.65,0]
                effects.hit(at: bite, size: 2, owner: -1, anchor: bite)
                healthQ12 = max(0, healthQ12 - spread.damageQ12(damage))
                if hp == 0 { player.stage(.idle, seconds: 0, collision: collision) }
                hurtTicks = 30
            }
        }
    }
}
