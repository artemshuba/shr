import SH1Assets
import simd

/// The light on a point of the floor, func_80055F08 with a normal that points up. In 1/128 of a texture.
struct FloorLight {
    /// The projection distance that the function sets, and the largest quotient of the GTE.
    private static let projection = 16, quotientLimit = 0x1ffff
    private static let screenLimit = 2047, cueLimit = 4096
    /// The darkest part of the cone, and the most that a point gets without facing the lamp.
    private static let threshold = 16, glowLimit = 48

    private let direction: SIMD3<Int>
    /// Native Q8.
    private let position: SIMD3<Int>
    private let cue, world, limit: Int
    /// The color of the light, 1 for a texture as it is.
    let tint: SIMD3<Float>

    init(_ lamp: MapLamp) {
        func native(_ v: SIMD3<Float>, _ scale: Float) -> SIMD3<Int> {
            SIMD3<Int>(v * SIMD3(scale, -scale, -scale), rounding: .toNearestOrAwayFromZero)
        }
        let light = lamp.environment
        direction = (native(lamp.direction, 4096) &* light.spot) &>> 12
        position = native(lamp.position, 256)
        cue = light.spot >> 8
        world = light.world >> 5
        limit = light.levelLimit
        tint = SIMD3<Float>(light.tint &>> 5) / 128
    }

    /// - Parameter point: Metres in world space.
    func level(at point: SIMD3<Float>) -> Int {
        let place = SIMD3<Int>(point * [256, -256, -256], rounding: .toNearestOrAwayFromZero), ray = place &- position
        let depth = min((ray &* ray).wrappedSum() >> 12, 0xffff)
        let quotient =
            depth * 2 > Self.projection
            ? min(((Self.projection << 17) / depth + 1) / 2, Self.quotientLimit)
            : Self.quotientLimit
        func project(_ value: Int) -> Int { min(max((value * quotient) >> 16, 0), Self.screenLimit) }

        let beam = project((direction &* ray).wrappedSum() >> 12), facing = project(ray.y)
        let glow = min((cue * quotient) >> 12, Self.cueLimit)
        let sum = max((facing * beam + facing * (glow >> 4)) >> 5 - Self.threshold, 0) + world
        return min(sum + min(beam >> 1 + glow >> 2, Self.glowLimit), limit)
    }
}
