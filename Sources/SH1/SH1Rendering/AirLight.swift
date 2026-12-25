import SH1Assets
import simd

/// How much light reaches what floats in the air, such as smoke, for the mods that draw it.
///
/// It covers the daylight or the lamps of the location and Harry's flashlight in every ``LightingMode``, but not the
/// flash of a shot. Shadows are left out.
package struct AirLight: Sendable {
    /// What is there without a lamp.
    enum Base: Sendable {
        /// The same everywhere, in linear light.
        case even(SIMD3<Float>)
        /// The light that ``RoomProbes`` has measured.
        case room(RoomProbes)
    }

    /// A lamp of the map. Its light goes to all sides here.
    struct Lamp: Sendable {
        let position, color: SIMD3<Float>
        /// In metres.
        let range: Float
    }

    /// The overcast sky of the streets by day.
    static let day = SIMD3<Float>(0.62, 0.64, 0.7)
    /// A room's grid holds the light of a white wall. A speck in the air has only its own small shadow side.
    private static let roomShare: Float = 0.4
    /// What the flashlight adds close to the lamp.
    private static let beamStrength: Float = 0.45

    var base = Base.even(day)
    var lamp: Lamp?
    var beam: SnowBeam?
    /// The point of the disc's coordinates that is drawn at zero.
    var origin = SIMD3<Float>.zero

    /// What a white speck returns, in linear light.
    /// - Parameter point: In the renderer's space, like ``StreetFrame/view``.
    package func color(at point: SIMD3<Float>) -> SIMD3<Float> {
        var sum =
            switch base {
            case .even(let color): color
            case .room(let probes): probes.mean(at: point + origin) * Self.roomShare
            }
        if let lamp {
            let reach = simd_distance(point, lamp.position) / lamp.range
            let share = max(0, 1 - reach * reach)
            sum += lamp.color * share * share
        }
        if let beam {
            let color = StreetLights.lampColor
            sum += SIMD3(color.x, color.y, color.z) * Self.beamStrength * beam.strength(at: point)
        }
        return sum
    }
}
