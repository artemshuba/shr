import Foundation
import SH1Assets
import simd

/// Particle families 15/16, 20/21 and 1 from env_effects.c. World coordinates
/// are independent of the renderer's local origin and the display refresh rate.
package struct CombatEffects: Sendable {
    package struct Flash: Sendable {
        package var muzzle: SIMD3<Float>
        package let direction: SIMD3<Float>
        package let shotgun: Bool
        package let angle: Float
        package let mirrored: Bool
        var ticks = 0
    }

    package struct Sprite: Sendable {
        package var point: SIMD3<Float>
        package let column, size: Int
        package let mirror: Bool
        package var age: Float
        let owner: Int?
        var anchor: SIMD3<Float>
        let speed: Float
        package var smoke: Bool { column == 7 }
        package var row: Int { smoke ? 5 + size : min(7, Int(age * 4096 / 327)) }
        package var radius: Float {
            if smoke { return (age * 64 + 16) / 256 }
            return (Float(size * (column < 5 ? 4 : 3)) + age * 8192 / 327) / 256
        }
        package var opacity: Float {
            if smoke { return max(0, min(128, age < 0.05 ? 48 + age * 1280 : 120 - age * 300)) / 128 }
            return max(0, 1 - age * 65536 / (327 * 255))
        }
    }

    private var random = ShotSpread()
    package private(set) var flash: Flash?
    package private(set) var sprites: [Sprite] = []

    mutating func advance(center: (Int) -> SIMD3<Float>) {
        if let age = flash?.ticks {
            if age + 1 >= 6 { flash = nil } else { flash?.ticks += 1 }
        }
        for i in sprites.indices {
            sprites[i].age += sprites[i].speed / 120
            if sprites[i].smoke {
                if sprites[i].age > 0.05 { sprites[i].point.y += 0.1 / 120 }
            } else if let owner = sprites[i].owner {
                // env_effects.c D_800C42E8, converting from positive-down Y.
                let d = center(owner) - sprites[i].anchor
                let speed: Float = 1.25 / 120
                let shift = simd_clamp(d, SIMD3(repeating: -speed), [speed, speed / 16, speed])
                sprites[i].anchor += shift
                sprites[i].point += shift
            }
        }
        sprites.removeAll { $0.age >= ($0.smoke ? 0.4 : 5233.0/4096) }
    }

    mutating func follow(_ point: SIMD3<Float>) { flash?.muzzle = point }

    private mutating func jitter(_ amplitude: Float) -> SIMD3<Float> {
        let v = SIMD3<Float>(Float(random.randomQ12()), Float(random.randomQ12()), Float(random.randomQ12()))
        return (v / 2048 - 1) * amplitude
    }

    mutating func shoot(at muzzle: SIMD3<Float>, direction: SIMD3<Float>, shotgun: Bool) {
        flash = Flash(muzzle: muzzle, direction: direction, shotgun: shotgun,
                      angle: Float(random.randomQ12() & 1023) * .pi / 2048, mirrored: random.randomQ12() & 1 == 1)
        for i in 0..<(shotgun ? 5 : 3) {
            let point = muzzle + jitter(128.0/4096)
            let tile = i < 3 ? i : random.randomQ12() % 3
            sprites.append(Sprite(point: point, column: 7, size: tile, mirror: false, age: 0, owner: nil, anchor: .zero,
                                  speed: 0.8 + Float(random.randomQ12()) * 0.4 / 4096))
        }
    }

    mutating func hit(at point: SIMD3<Float>, size: Int, owner: Int, anchor: SIMD3<Float>) {
        for _ in 0..<min(3,size) {
            let p = point + jitter(256.0/4096)
            let tile = random.randomQ12() & 1 == 0 ? 2 + random.randomQ12() % 3 : 5 + random.randomQ12() % 2
            sprites.append(Sprite(point: p, column: tile, size: 6 * size, mirror: random.randomQ12() & 1 == 1,
                                  age: Float(random.randomQ12() & 255) / 4096, owner: owner, anchor: anchor, speed: 1))
        }
    }
}
