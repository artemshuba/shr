import Foundation
import SH1Game
import SHCore
import simd

/// How the PS1 shows a body close to the camera.
///
/// Its divider cannot magnify a point more than twice. What is nearer than half the distance of the screen therefore
/// stops growing and looks smaller than it should, such as the head of Harry in ``SelfView``. A point moves here along
/// the ray to the place on the screen that the original gives it.
struct NearProjection {
    /// Units of a model in a metre.
    private static let unitsPerMetre: Float = 256
    /// What the divider yields at most.
    private static let mostScale: Float = 131071.0 / 65536
    /// Corners are no farther than this from the joints that matter, in metres.
    private static let reach: Float = 1.1
    /// Closer points keep their order between the two depths, but never cross the near plane of the camera.
    private static let depths: ClosedRange<Float> = 0.06...0.12

    private let view: CameraView
    /// From the axes of the model to those of the view.
    private let turn: simd_quatf
    /// The origin of the model in the space of the view.
    private let origin: SIMD3<Float>
    /// On the axes of the model.
    private let eye: SIMD3<Float>
    /// Where the scale stops growing, in metres from the eye.
    private let limit: Float

    /// - Parameters:
    ///   - fov: The vertical field of view, in degrees.
    ///   - place: The origin of the model in the space of the view.
    ///   - yaw: Of the model, as for ``CharacterMesh/place(at:yaw:)``.
    init(_ view: CameraView, fov: Float, place: SIMD3<Float>, yaw: Float) {
        self.view = view
        origin = place
        turn = simd_quatf(angle: -yaw, axis: [0, 1, 0])
        eye = turn.inverse.act(view.eye - place)
        limit = PALCamera.squareLines / 2 / tan(fov * .pi / 360) / Self.mostScale / Self.unitsPerMetre
    }

    /// Whether any part of a body can be close enough.
    func concerns(_ joints: [simd_float4x4]) -> Bool {
        joints.contains { simd_distance(SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z), eye) < Self.reach }
    }

    /// Moves the corners of triangles, three of each.
    func apply(to corners: inout [SIMD3<Float>]) {
        for start in stride(from: 0, to: corners.count - 2, by: 3) {
            let triangle = start..<start + 3
            if triangle.allSatisfy({ place(of: corners[$0]).z <= 0 }) {
                // The original leaves out what is all behind the eye.
                for index in triangle { corners[index] = eye }
            } else {
                for index in triangle { corners[index] = moved(corners[index]) }
            }
        }
    }

    /// Where the picture shows a point of the model.
    private func place(of point: SIMD3<Float>) -> SIMD3<Float> { view.place(of: turn.act(point) + origin) }

    private func moved(_ point: SIMD3<Float>) -> SIMD3<Float> {
        let place = place(of: point), depth = place.z
        guard depth < limit else { return point }

        let low = Self.depths.lowerBound, high = Self.depths.upperBound
        let shown = depth < high ? low + (high - low) * exp((depth - high) / (high - low)) : depth
        let result = view.point(at: [place.x * shown / limit, place.y * shown / limit, shown])
        return turn.inverse.act(result - origin)
    }
}
