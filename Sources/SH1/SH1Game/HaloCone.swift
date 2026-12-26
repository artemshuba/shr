import SH1Assets
import simd

/// Half of the light around the boss at the end of the game, as it is on one frame. World space
package struct HaloCone: Sendable {
    /// The middle of its bright end and of its dark one.
    package let near, far: SIMD3<Float>
    /// Q8
    package let radius: Int
    /// Q12
    package let brightness: Int
    /// The brightest that it gets, 8 bits.
    package let limit: Int
    /// Whether it looks smaller from far away.
    package let shrinks: Bool

    /// Its color in the middle, `field_18` of `D_800F4B40`. 8 bits
    private static let color = SIMD3(250, 200, 150)

    init(near: SIMD3<Float>, far: SIMD3<Float>, radius: Int, brightness: Int, limit: Int, shrinks: Bool) {
        self.near = near
        self.far = far
        self.radius = radius
        self.brightness = brightness
        self.limit = limit
        self.shrinks = shrinks
    }

    /// The light as the functions of the last room draw it.
    init(_ cone: MapEffects.Cone) {
        self.init(
            near: CombatSpace.world(cone.near), far: CombatSpace.world(cone.far), radius: cone.radius >> 4,
            brightness: cone.brightness, limit: cone.limit, shrinks: cone.shrinks)
    }

    /// The color at one step of the profile, 8 bits. func_800E2968
    package func color(at level: Int) -> SIMD3<Float> {
        let light = (Self.color &* level) &>> 12
        return SIMD3<Float>(pointwiseMin((light &* brightness) &>> 12, SIMD3(repeating: limit)))
    }

    /// `vwOresenHokan`. How bright the halo is at a share of the way to its edge, Q12.
    package static func level(at share: Int, in profile: [Int]) -> Int {
        let width = 4096 / (profile.count - 1), index = share / width, rest = share % width
        guard share < 4096, index < profile.count - 1 else { return profile[profile.count - 1] }

        return (profile[index] * (width - rest) + profile[index + 1] * rest) / width
    }
}
