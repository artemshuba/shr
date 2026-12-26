import Foundation
import SHCore
import Testing
import simd

@testable import SH1Rendering

struct NearProjectionTests {
    /// PALCamera at 240 units, which gives a limit of 120 of them.
    private static let fov = 2 * atan(Float(127.5) / 240) * 180 / .pi
    private static let pose = CameraPose(position: [3, 1.8, -2], yaw: 0.7, pitch: 0.2, roll: 0.1)

    private let view = CameraView(Self.pose)

    /// The pixel that RTPS gives a point in units of the camera: no divisor below half the distance of the screen.
    private static func pixel(_ point: SIMD3<Float>) -> SIMD2<Float> {
        SIMD2(point.x, point.y) * (point.z > 120 ? 240 / point.z : 131071 / 65536)
    }

    @Test func cornersGoWhereTheOriginalDrawsThem() {
        let place = SIMD3<Float>(2.5, 1, -2.4), yaw: Float = 1.3
        let near = NearProjection(view, fov: Self.fov, place: place, yaw: yaw)
        let turn = simd_quatf(angle: -yaw, axis: [0, 1, 0])
        let points: [SIMD3<Float>] = [
            [20, -30, 60], [-15, 10, -20], [5, 5, 119], [40, 30, 200], [-60, 8, 30], [1, 2, 3],
        ]
        var corners = points.map { point in
            let way = (view.right * point.x + view.up * point.y + view.forward * point.z) / 256
            return turn.inverse.act(view.eye + way - place)
        }
        near.apply(to: &corners)

        var depths = [Float]()
        for (corner, point) in zip(corners, points) {
            let way = turn.act(corner) + place - view.eye, depth = simd_dot(way, view.forward)
            let shown = SIMD2(simd_dot(way, view.right), simd_dot(way, view.up)) / depth * 240
            #expect(depth > 0.05 && simd_distance(shown, Self.pixel(point)) < 0.05)
            depths.append(depth)
        }
        #expect(depths[1] < depths[5] && depths[5] < depths[4] && depths[4] < depths[0])
        #expect(abs(depths[3] - 200.0 / 256) < 0.001)
    }

    @Test func whatIsBehindDisappears() {
        let near = NearProjection(view, fov: Self.fov, place: .zero, yaw: 0)
        var corners = [SIMD3<Float>(0, 0, -0.1), [0.1, 0, -0.2], [0, 0.1, -0.3]].map {
            view.eye + view.right * $0.x + view.up * $0.y + view.forward * $0.z
        }
        near.apply(to: &corners)
        #expect(corners[0] == corners[1] && corners[1] == corners[2])
    }

    @Test func onlyCloseBodiesNeedIt() {
        let near = NearProjection(view, fov: Self.fov, place: .zero, yaw: 0)
        var close = matrix_identity_float4x4, far = matrix_identity_float4x4
        close.columns.3 = SIMD4(view.eye + view.forward / 2, 1)
        far.columns.3 = SIMD4(view.eye + view.forward * 2, 1)
        #expect(near.concerns([far, close]) && !near.concerns([far]))
    }
}
