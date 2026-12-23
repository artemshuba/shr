import Foundation
import SHCore
import SH1Assets
import simd

/// Player_CombatUpdate supplies the previous joint translation to
/// Combat_AttackPerform. Yaw uses the current hand, pitch comes from
/// the lock. Only the alternate 20-degree search overrides both angles.
struct GunRay {
    let origin: SIMD3<Float>
    let yaw, pitch: Int

    static func joint(_ position: SIMD3<Float>) -> SIMD3<Float> {
        (position * 256).rounded(.toNearestOrAwayFromZero) / 256
    }

    func direction(radius: Int = 0, ring: Int = 0) -> SIMD3<Float> {
        directionQ12(radius: radius, ring: ring).rendered
    }

    func directionQ12(radius: Int, ring: Int) -> SIMD3<Int> {
        let h = yaw + ((radius * CombatAngles.sine(ring)) >> 12)
        let v = pitch + ((radius * CombatAngles.sine(ring + 1024)) >> 12)
        return CombatAngles(yaw: h, pitch: v).direction
    }
}

extension CombatTrace {
    func gunRay(
        from origin: SIMD3<Float>, hand: SIMD3<Float>, yaw: Float,
        lock: AimLock?, rules: AimRules
    ) -> GunRay {
        guard let lock, let body = bodies[lock.index] else {
            return GunRay(origin: origin, yaw: Int((yaw * 2048 / .pi).rounded()), pitch: 1024)
        }
        if !rules.extraAutoAiming,
            let base = self.lock(from: origin, yaw: yaw, previous: lock.index, search: rules.sustained),
            let shot = refine(base.index, from: origin), let victim = bodies[shot.index]
        {
            let angles = AimOffset(from: origin, to: victim.center)
            return GunRay(origin: origin, yaw: angles.yaw, pitch: shot.pitch)
        }
        let bearing = AimOffset(from: hand, to: body.center).yaw
        return GunRay(origin: origin, yaw: bearing, pitch: lock.pitch)
    }
}

/// Player and target positions used by Combat_AttackUpdate before the enemy
/// slots advance. This is the distance between actors, separate from the ray.
struct ShotTarget {
    let squared: Int
    let fallen: Bool

    init(deltaQ12 d: SIMD3<Int>, fallen: Bool = false) {
        squared = ((d.x * d.x) >> 12) + ((d.y * d.y) >> 12) + ((d.z * d.z) >> 12)
        self.fallen = fallen
    }

    init(from start: SIMD3<Float>, to end: SIMD3<Float>, fallen: Bool) {
        let a = SIMD3<Int>((start * 4096).rounded(.toNearestOrAwayFromZero))
        let b = SIMD3<Int>((end * 4096).rounded(.toNearestOrAwayFromZero))
        self.init(deltaQ12: a &- b, fallen: fallen)
    }
}

struct ShotContact {
    let index: Int
    let point: SIMD3<Float>
    let damage: Int
    let impulse: SIMD3<Float>
}

extension GunAttack {
    func spreadRadius(aimTime: Int, target: ShotTarget?, dark: Bool = false) -> Int {
        // field_104 in [0.5, 2] seconds scales the row's inaccuracy by 1.75...0.25.
        let elapsed = min(8192, max(2048, aimTime))
        let factor = 7168 + (((elapsed - 2048) * 4096 / 6144 * -6144) >> 12)
        var radius = min(170, (factor * inaccuracy) >> 12)
        if dark && radius < 170 { radius = (radius + 170) / 2 }
        guard let target else { return radius }
        if target.fallen {
            let squared = max(0, target.squared - 2048)
            if squared < 16 * 4096 { radius = (radius * (squared >> 4)) >> 12 }
        }
        if dark { return radius }
        let distance = CombatRoot.q12(target.squared)
        if distance <= 2 * 4096 { return 0 }
        return distance <= range * 4096 / 3 ? radius - radius / 2 : radius
    }
}

extension CombatRandom {
    // Combat_HitApply 1264–1292. Green adds a random Q12 amount
    // before the common damage roll. Keep the fractional HP until then.
    private mutating func blasterDamage(_ base: Int, color: BlasterColor) -> Int {
        let amount = base * 4096
        let scaled =
            switch color {
            case .red: amount
            case .yellow: amount * 3
            case .green: (amount + randomQ12(.blaster) * 50) * 5
            }
        let variance = (18432 - randomQ12(.damage)) / 4
        return (scaled * variance) >> 12
    }

    mutating func fire(
        weapon: Weapon, ray: GunRay, aimTime: Int, target: ShotTarget?,
        trace: CombatTrace, dark: Bool = false, blaster: BlasterColor = .red,
        onImpact: (Int, SIMD3<Float>, inout CombatRandom) -> Void = { _, _, _ in },
        onMiss: (SIMD3<Float>) -> Void = { _ in }
    )
        -> [ShotContact]
    {
        guard let gun = weapon.gun else { return [] }
        let error: Int
        if gun.pellets == 1 {
            let spread = gun.spreadRadius(aimTime: aimTime, target: target, dark: dark)
            error = (spread * randomQ12(.spread)) >> 12
        } else {
            error = gun.inaccuracy
        }
        var hits: [ShotContact] = []
        for pellet in 0..<gun.pellets {
            let radius = (error * randomQ12(.radius)) >> 12
            let angle = pellet * gun.step * gun.ring + ((gun.ring * (randomQ12(.angle) - 2048)) >> 12)
            let direction = ray.directionQ12(radius: radius, ring: angle)
            let delta = direction.rendered * Float(gun.range)
            if let hit = trace.first(from: ray.origin, along: delta) {
                // Combat_HitApply clears all shotgun push components. For the
                // rifle, apply shock to the unit vector before converting axes.
                let push = weapon == .shotgun ? SIMD3<Int>.zero : (direction &* gun.shock) &>> 12
                let damage = weapon == .blaster ? blasterDamage(gun.damage, color: blaster) : damageQ12(gun.damage)
                hits.append(
                    ShotContact(
                        index: hit.index, point: hit.point, damage: damage,
                        impulse: push.rendered))
                // Combat_HitApply spawns particles before the next pellet draws its radius.
                onImpact(hit.index, hit.point, &self)
            } else {
                onMiss(delta)
            }
        }
        return hits
    }
}
