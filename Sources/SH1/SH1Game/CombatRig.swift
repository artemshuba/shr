import Foundation
import SHCore
import SH1Assets
import simd

/// Inner hit volume. The continuous segment helper also serves navigation.
struct BodyVolume: Sendable {
    let center: SIMD3<Float>
    let bottom, top, radius, baseY: Float

    init(center: SIMD3<Float>, bottom: Float, top: Float, radius: Float, baseY: Float = 0) {
        self.center = center
        self.baseY = baseY
        self.bottom = bottom
        self.top = top
        self.radius = radius
    }

    static func harry(_ position: SIMD3<Float>, thrown body: PlayerThrow.Body) -> Self {
        Self(
            center: position + [0, -GroanerMovement.metres(body.middle), 0], bottom: position.y,
            top: position.y - GroanerMovement.metres(body.top), radius: GroanerMovement.metres(body.inner),
            baseY: position.y)
    }

    static func harry(_ position: SIMD3<Float>, box: SIMD2<Int> = .zero, radius: Int = 942) -> Self {
        Self(
            center: position + [Float(box.x) / 4096, 4505.0 / 4096, -Float(box.y) / 4096], bottom: position.y,
            top: position.y + 6553.0 / 4096,
            radius: GroanerMovement.metres(radius), baseY: position.y)
    }

    init(_ dog: Groaner, shapes: GroanerCollision) {
        self.init(dog, shape: shapes.shape(dog.playback.rows))
    }

    init(_ dog: Groaner, shape: EnemyShape) {
        self.init(position: dog.position, yaw: dog.movement.yaw, shape: shape)
    }

    init(position: SIMD3<Float>, yaw: Int, shape: EnemyShape) {
        let offset = GroanerMovement.rotate(shape.offset, by: yaw)
        center = position + [offset.x, shape.aim, offset.y]
        baseY = position.y
        bottom = position.y + shape.bottom
        top = position.y + shape.top
        radius = shape.radius
    }

    func contact(from start: SIMD3<Float>, along delta: SIMD3<Float>) -> Float? {
        let p = SIMD2(start.x - center.x, start.z - center.z)
        let v = SIMD2(delta.x, delta.z)
        let a = simd_length_squared(v), b = simd_dot(p, v), c = simd_length_squared(p) - radius * radius
        var near: Float = 0, far: Float = 1
        if a > 1e-10 {
            let d = b * b - a * c
            guard d >= 0 else { return nil }
            near = max(near, (-b - sqrt(d)) / a)
            far = min(far, (-b + sqrt(d)) / a)
        } else if c > 0 {
            return nil
        }
        if abs(delta.y) > 1e-6 {
            let lo = (bottom - start.y) / delta.y, hi = (top - start.y) / delta.y
            near = max(near, min(lo, hi))
            far = min(far, max(lo, hi))
        } else if start.y < bottom || start.y > top {
            return nil
        }
        return near <= far ? near : nil
    }
}

/// The outer cylinder uses bottomExtent, not the hit box's height.
/// The two radii add, less a margin if the other body has a lower priority.
struct ActorCylinder: Sendable {
    let point: SIMD2<Float>
    let bottom, top, radius: Float
    var inner: BodyVolume?
    var priority = CollisionPriority.normal
    /// The most that this body slows one of higher priority, Q12.
    var slowdown = Self.defaultSlowdown

    var outer: BodyVolume {
        BodyVolume(center: [point.x, 0, point.y], bottom: bottom, top: top, radius: radius)
    }

    static func harry(_ position: SIMD3<Float>, box: SIMD2<Int> = .zero) -> Self {
        Self(
            point: [position.x, position.z], bottom: position.y, top: position.y + 6553.0 / 4096,
            radius: 1228.0 / 4096, inner: .harry(position, box: box))
    }

    static func harry(_ position: SIMD3<Float>, thrown body: PlayerThrow.Body) -> Self {
        let inner = BodyVolume.harry(position, thrown: body)
        return Self(
            point: [position.x, position.z], bottom: inner.bottom, top: inner.top, radius: 1228.0 / 4096, inner: inner)
    }

    static func harry(_ position: SIMD3<Float>, pinned body: PlayerPin.Body) -> Self {
        let point = SIMD2(
            position.x + GroanerMovement.metres(body.offset.x),
            position.z - GroanerMovement.metres(body.offset.y))
        return Self(
            point: point, bottom: position.y,
            top: position.y + 6553.0 / 4096, radius: GroanerMovement.metres(body.outer),
            inner: .harry(position, radius: body.inner))
    }
}

extension ActorCylinder {
    init(
        position: SIMD3<Float>, yaw: Int, shape: EnemyShape, priority: CollisionPriority = .normal,
        slowdown: Int = Self.defaultSlowdown
    ) {
        let offset = GroanerMovement.rotate(shape.cylinder, by: yaw)
        self.init(
            point: [position.x + offset.x, position.z + offset.y],
            bottom: position.y + shape.floor, top: position.y + shape.top, radius: shape.outerRadius,
            inner: BodyVolume(position: position, yaw: yaw, shape: shape), priority: priority, slowdown: slowdown)
    }
}

/// Resolves animated joints and collision volumes from disc assets or a test rig.
struct CombatRig: Sendable {
    typealias Grip = (hand: SIMD3<Float>, tip: SIMD3<Float>)
    let assets: CombatAssets?
    let groaner: GroanerForm
    let restingFoot: @Sendable (TownPlayer, Weapon) -> SIMD3<Float>
    private let footLine: @Sendable (TownPlayer, PoseSample, Weapon?) -> MeleeLine
    let grip: @Sendable (TownPlayer, Weapon, PoseSample?, Float, Float, Int?) -> Grip

    func foot(_ player: TownPlayer, _ sample: PoseSample, weapon: Weapon? = nil) -> MeleeLine {
        footLine(player, sample, weapon)
    }

    init(
        body: @escaping @Sendable (Groaner) -> BodyVolume,
        foot: @escaping @Sendable (TownPlayer, PoseSample) -> MeleeLine,
        grip: @escaping @Sendable (TownPlayer, Weapon, PoseSample?, Float, Float, Int?) -> Grip
    ) {
        assets = nil
        groaner = GroanerForm(body: body)
        footLine = { player, sample, _ in foot(player, sample) }
        restingFoot = { player, _ in foot(player, player.sample).hand }
        self.grip = grip
    }

    init(_ assets: CombatAssets) {
        self.assets = assets
        groaner = GroanerForm(assets)
        restingFoot = { player, weapon in
            assets.footStrike(player.sample, position: player.position, heading: player.yaw, weapon: weapon).foot
        }
        footLine = { player, sample, weapon in
            let strike = assets.footStrike(sample, position: player.position, heading: player.yaw, weapon: weapon)
            return MeleeLine(hand: strike.foot, direction: simd_normalize(strike.toe - strike.foot))
        }
        grip = { player, weapon, sample, pitch, twist, reach in
            assets[weapon].anchors(
                hero: assets.hero, locomotion: player.sample, upper: sample,
                position: player.position, heading: player.yaw, pitch: pitch, yaw: twist, reach: reach)
        }
    }
}
