import Foundation
import SH1Assets
import simd

/// Particle families 15/16, 20/21 and 1/2 from env_effects.c. World coordinates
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

    // env_effects.c func_8005F6B0 / func_800611C0. Type 2 is invisible
    // while airborne. It then spreads across the floor in eight TIM frames.
    package struct Stain: Sendable, Equatable {
        package var point: SIMD3<Float>
        package let pattern: Int
        let size: Int
        var age: Float
        package var column: Int { pattern & 8 == 0 ? 1 : 0 }
        package var row: Int { min(7, Int(age * 4096) / 408) }
        package var radius: Float {
            Float(min(size * 32, Int(age * 4096) * size * 16 / 816)) / 4096
        }
    }

    private struct Drop: Sendable {
        var point: SIMD3<Float>
        var velocity: Float
        let floor: Float
        let pattern, size, owner: Int
        var anchor: SIMD3<Float>
    }

    private var drops: [Drop] = []
    private var dropRandom = ShotSpread()
    private var dropClock = 0
    package private(set) var stains: [Stain] = []
    private var random = ShotSpread()
    package private(set) var flash: Flash?
    package private(set) var sprites: [Sprite] = []

    mutating func advance(ground: (SIMD2<Float>) -> Float?, center: (Int) -> SIMD3<Float>) {
        for i in stains.indices where stains[i].age < 3264.0/4096 {
            stains[i].age = min(3264.0/4096, stains[i].age + 1.0/120)
        }
        // The original adds velocity directly to position each update.
        // Sample that recurrence at nominal PAL cadence, independent of display FPS.
        dropClock += 25
        if dropClock >= 120 {
            dropClock -= 120
            for i in drops.indices.reversed() {
                var drop = drops[i]
                let limit = SIMD3<Float>(repeating: 0.05)
                let shift = simd_clamp(center(drop.owner) - drop.anchor, -limit, [limit.x,0.05/16,limit.z])
                drop.anchor += shift
                drop.point += shift
                drop.velocity = max(-2, drop.velocity - 9.8/25/4)
                drop.point.y += drop.velocity
                if drop.point.y >= drop.floor {
                    drops[i] = drop
                    continue
                }
                drops.remove(at: i)
                let x = drop.point.x, z = drop.point.z, r = Float(drop.size) / 128
                let taps: [SIMD2<Float>] = [[x+r,z],[x-r,z],[x,z+r],[x,z-r]]
                guard taps.allSatisfy({ (ground($0) ?? -.infinity) >= drop.floor - 0.2 }) else { continue }
                stains.append(Stain(point: [x,drop.floor,z], pattern: drop.pattern, size: drop.size,
                                    age: Float(dropRandom.rand16() & 255) / 4096))
            }
        }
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

    mutating func hit(at point: SIMD3<Float>, size: Int, owner: Int, anchor: SIMD3<Float>,
                      ground: (SIMD2<Float>) -> Float?) {
        for _ in 0..<min(3,size) {
            let p = point + jitter(256.0/4096)
            let tile = random.randomQ12() & 1 == 0 ? 2 + random.randomQ12() % 3 : 5 + random.randomQ12() % 2
            sprites.append(Sprite(point: p, column: tile, size: 6 * size, mirror: random.randomQ12() & 1 == 1,
                                  age: Float(random.randomQ12() & 255) / 4096, owner: owner, anchor: anchor, speed: 1))
        }
        // MAP0_S00 header +0x5C. Replace only fully settled marks.
        let count = size == 4 ? 1 + (dropRandom.rand16() & 3) : size == 3 ? 1 + (dropRandom.rand16() & 1) : 1
        for _ in 0..<count {
            let x = point.x + Float((dropRandom.rand16() & 2047) - 1023) / 4096
            let y = point.y - Float((dropRandom.rand16() & 4095) - 2047) / 4096
            let z = point.z + Float((dropRandom.rand16() & 2047) - 1023) / 4096
            guard let floor = ground([x,z]), floor <= point.y + 0.2 else { continue }
            if drops.count + stains.count >= 150 {
                guard let i = stains.firstIndex(where: { $0.age >= 3264.0/4096 }) else { break }
                stains.remove(at: i)
            }
            drops.append(Drop(point: [x,max(y,floor),z], velocity: Float(dropRandom.rand16() & 2048) / 4096,
                              floor: floor, pattern: dropRandom.rand16() & 15, size: 6 + (dropRandom.rand16() & 15),
                              owner: owner, anchor: anchor))
        }
    }
}
