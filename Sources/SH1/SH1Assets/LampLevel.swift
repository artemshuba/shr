/// How much of a map's lamp gets to a point of the air, func_80055648 and func_80055D78. Particles take one level for
/// all of their corners.
package struct LampLevel: Sendable {
    /// D_800AE1B4 in BODYPROG.BIN, Q12: the level next to the lamp and what a metre takes from it.
    private static let start = 204, slope = -311
    /// 1.3 and 2.3 in Q12. The lamp reaches further ahead than back.
    private static let shift = 5324, span = 9420

    /// How the level falls along one axis, Q12 for each unit of Q8.
    private struct Falloff {
        let ahead, back: Int
    }

    private let axes: [Falloff]
    private let start, world, limit: Int
    /// Native Q12.
    private let position: SIMD3<Int>

    package init(_ lamp: MapLamp, environment: LightEnvironment) {
        func native(_ v: SIMD3<Float>) -> SIMD3<Int> { SIMD3<Int>(v * SIMD3(4096, -4096, -4096)) }
        let direction = native(lamp.direction), intensity = environment.spot
        func falloff(_ way: Int) -> Int {
            let reach = ((way + Self.shift) << 12) / Self.span
            return (((Self.slope * ((1024 << 12) / reach)) >> 10) * intensity) >> 12
        }
        axes = (0..<3).map { Falloff(ahead: falloff(direction[$0]), back: falloff(-direction[$0])) }
        start = (Self.start * intensity) >> 12
        world = environment.world >> 5
        limit = environment.levelLimit
        position = native(lamp.position)
    }

    /// In 1/128 of a texture.
    /// - Parameter point: Native Q12.
    package func level(at point: SIMD3<Int>) -> Int {
        let offset = (point &>> 4) &- (position &>> 4)
        let light = axes.enumerated().reduce(255) { level, axis in
            let way = offset[axis.offset]
            return min(level, start + (((way < 0 ? axis.element.back : axis.element.ahead) * abs(way)) >> 12))
        }
        return min(max(light + world, 0), limit)
    }
}
