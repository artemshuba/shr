import SH1Assets
import simd

/// Snow that the wind carries into a room through open windows. It follows the switch of a mod.
package struct RoomDraft: Sendable {
    /// An upright rectangle in the wall, in metres in the coordinates of the disc's map.
    package struct Opening: Sendable {
        let low, high: SIMD3<Float>

        package init(from low: SIMD3<Float>, to high: SIMD3<Float>) {
            self.low = low
            self.high = high
        }
    }

    /// The ``ModSwitch/id`` of the mod.
    let mod: String
    let openings: [Opening]
    /// Where the draft blows, level and of length 1.
    let direction: SIMD3<Float>
    /// It snows in only while this part of the map is shown.
    let part: MapProp.Kind

    /// - Parameter mod: The ``ModSwitch/id`` of the mod that it belongs to.
    package init(mod: String, openings: [Opening], direction: SIMD3<Float>, while part: MapProp.Kind) {
        self.mod = mod
        self.openings = openings
        self.direction = simd_normalize(direction)
        self.part = part
    }
}
