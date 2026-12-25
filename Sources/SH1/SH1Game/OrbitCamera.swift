import SHCore
import SH1Assets
import simd

/// The camera of the fight on the merry-go-round, func_800E15FC of MAP6_S04. It goes around the middle on a circle and
/// keeps to one side of Harry.
///
/// Angles are those of the map in radians: 0 looks north, and a quarter turn looks east.
struct OrbitCamera: Sendable {
    /// What the camera sees on one update, in the space of the world.
    struct Shot: Sendable {
        let eye, target: SIMD3<Float>
    }

    /// The original counts 4096 units a turn and drops what is less than one.
    private static let quarter = unit * 1024
    private static let unit = Float.pi / 2048
    /// The middle of the merry-go-round on the map, X and Z.
    private static let center = SIMD2<Float>(20, 100)
    /// The circle of the camera and its height, in metres.
    private static let radius: Float = 5.5, height: Float = 2.4
    /// It looks at a point so far ahead, 20° under it.
    private static let reach: Float = 3, tilt = unit * 227
    /// The camera is 37.5° around the circle from Harry, up to 22.5° more when he comes toward it and less when he goes away.
    private static let lead = unit * 426, leadSwing = unit * 256
    /// Up to 10° while the player looks ahead, when the camera stays behind Harry.
    private static let farSwing = unit * -113
    /// The point that Harry looks at when the player looks ahead, in metres.
    private static let farReach: Float = 8
    /// The camera looks up to 25° past Harry to the side that he looks to, and at a point closer to the middle than he is.
    private static let watchSwing = unit * 284, watchGap: Float = 0.4
    /// It never turns closer than 45° to the way out from the middle, measured from the direction of the circle.
    private static let watchLimits = (left: unit * 1536, right: unit * 512)
    /// Turns a second and its rates, for the way around the circle and for the look.
    private static let orbitRates = (acceleration: 0.5 * 2 * Float.pi, maximum: 0.7 * 2 * Float.pi, braking: Float(5))
    private static let lookRates = (acceleration: 2 * 2 * Float.pi, maximum: 2 * 2 * Float.pi, braking: Float(8))

    /// Where the camera is on its circle, and where it looks. D_800EBB58
    private(set) var angle: Float = 0, look: Float = 0
    private var orbit = CameraAxis(), pan = CameraAxis()
    /// Where the camera was on the last update, on the map. Nil before the first one.
    private var eye: SIMD2<Float>?

    /// The next update shows the ideal picture at once.
    mutating func reset() {
        orbit = CameraAxis()
        pan = CameraAxis()
        eye = nil
    }

    /// - Parameters:
    ///   - harry: His place on the map, X and Z.
    ///   - yaw: Where he looks.
    ///   - looksAhead: Whether the player wants to see what is ahead of him.
    mutating func update(harry: SIMD2<Float>, yaw: Float, looksAhead: Bool, seconds dt: Float) -> Shot {
        let isFirst = eye == nil
        let place = Self.angle(harry - Self.center), swing = cos(yaw - place - Self.quarter)
        let ideal: Float
        if looksAhead {
            ideal = place + swing * Self.farSwing
        } else {
            let isLeft = isFirst || (angle - place).wrapped > 0
            ideal = place + swing * Self.leadSwing + (isLeft ? Self.lead : -Self.lead)
        }
        if isFirst {
            angle = ideal
        } else {
            let rates = Self.orbitRates
            angle += orbit.advance(
                error: (ideal - angle).wrapped, acceleration: rates.acceleration, maximum: rates.maximum,
                braking: rates.braking, seconds: dt)
        }

        let next = Self.center + Self.way(angle) * Self.radius
        let watched =
            looksAhead
            ? Self.angle(harry + Self.way(yaw) * Self.farReach - (eye ?? next))
            : watch(harry, yaw: yaw, place: place, swing: swing, from: next)
        eye = next
        if isFirst {
            look = watched
        } else {
            let rates = Self.lookRates
            look += pan.advance(
                error: (watched - look).wrapped, acceleration: rates.acceleration, maximum: rates.maximum,
                braking: rates.braking, seconds: dt)
        }

        let point = next + Self.way(look) * Self.reach
        return Shot(
            eye: [next.x, Self.height, -next.y],
            target: [point.x, Self.height - tan(Self.tilt) * Self.reach, -point.y])
    }

    /// The angle of a way on the map, as `ratan2` has it.
    private static func angle(_ way: SIMD2<Float>) -> Float { atan2(way.x, way.y) }
    private static func way(_ angle: Float) -> SIMD2<Float> { [sin(angle), cos(angle)] }

    private func watch(
        _ harry: SIMD2<Float>, yaw: Float, place: Float, swing: Float, from eye: SIMD2<Float>
    ) -> Float {
        let distance = cos(yaw - place) + simd_distance(harry, Self.center) - Self.watchGap
        let point = Self.center + Self.way(place + swing * Self.watchSwing) * distance
        let watched = Self.angle(point - eye)

        let circle = Self.angle(eye - Self.center), side = (watched - circle - Self.quarter).wrapped
        if (angle - place).wrapped > 0 {
            return (side - Self.watchLimits.left).wrapped < 0 ? circle + Self.quarter + Self.watchLimits.left : watched
        }
        return (side - Self.watchLimits.right).wrapped > 0 ? circle + Self.quarter + Self.watchLimits.right : watched
    }
}
