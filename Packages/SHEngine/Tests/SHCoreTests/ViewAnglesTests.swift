import SHCore
import simd
import Testing

struct ViewAnglesTests {
    private static let samples = [
        ViewAngles.zero, ViewAngles(yaw: 2, pitch: 0.4), ViewAngles(yaw: -2.8, pitch: -1.2, roll: 0.3),
        ViewAngles(yaw: 1, pitch: 1.4, roll: -2.5),
    ]

    @Test(arguments: samples) func rotationKeepsTheAngles(_ angles: ViewAngles) {
        let same = ViewAngles(rotation: angles.rotation)
        #expect(abs(same.yaw - angles.yaw) < 0.001 && abs(same.pitch - angles.pitch) < 0.001)
        #expect(abs(same.roll - angles.roll) < 0.001)
    }

    @Test(arguments: samples) func rotationAgreesWithTheView(_ angles: ViewAngles) {
        let view = CameraView(CameraPose(position: .zero, angles: angles)), turn = angles.rotation
        #expect(simd_distance(view.right, turn.act([1, 0, 0])) < 0.001)
        #expect(simd_distance(view.up, turn.act([0, 1, 0])) < 0.001)
        #expect(simd_distance(view.forward, turn.act([0, 0, -1])) < 0.001)
    }

    @Test func positiveRollLeansToTheRight() {
        let view = CameraView(CameraPose(position: .zero, yaw: 0, pitch: 0, roll: 0.2))
        #expect(view.up.x > 0 && view.right.y < 0)
    }

    /// The top of the picture stays where it is on the ground, however yaw and roll share the turn.
    @Test func headingIgnoresHowTheTurnIsShared() {
        let level = CameraPose(position: .zero, yaw: 0.5, pitch: 1.5)
        #expect(level.heading == 0.5)
        let leaning = CameraPose(position: .zero, yaw: 0.1, pitch: 1.5, roll: 0.4)
        #expect(abs(leaning.heading - level.heading) < 0.02)
    }

    @Test func interpolationTakesTheShortWay() {
        let first = CameraPose(position: .zero, yaw: 3, pitch: 1.56, roll: 0.1)
        let last = CameraPose(position: [2, 0, 0], yaw: -3, pitch: 1.56, roll: 0.1)
        let middle = first.interpolated(to: last, fraction: 0.5)
        #expect(middle.position.x == 1)
        let whole = angle(from: first, to: last), half = angle(from: first, to: middle)
        #expect(abs(half - whole / 2) < 0.001 && whole < 0.3)
    }

    private func angle(from first: CameraPose, to last: CameraPose) -> Float {
        let turn = first.angles.rotation.inverse * last.angles.rotation
        return 2 * asin(min(1, simd_length(turn.imag)))
    }
}
