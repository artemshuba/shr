import SHCore
import simd
import Testing

@Test func gamepadReportsEdgesInOrder() {
    let before = GamepadState(buttons: [.south, .up])
    let after = GamepadState(buttons: [.menu, .up, .west])
    #expect(after.pressed(since: before) == [.west, .menu])
    #expect(after.released(since: before) == [.south])
    #expect(after.pressed(since: after).isEmpty && after.released(since: after).isEmpty)
}

@Test func triggerIgnoresJitterAroundItsThreshold() {
    var state = GamepadState()
    var held: [Bool] = []
    for travel: Float in [0.49, 0.5, 0.45, 0.3, 0.29, 0.45, 1, 0] {
        state.setTrigger(.rightTrigger, travel: travel)
        held.append(state.buttons.contains(.rightTrigger))
    }
    #expect(held == [false, true, true, true, false, false, true, false])
}

@Test func stickStartsAtZeroPastItsDeadZone() {
    #expect(SIMD2<Float>(0.1, -0.1).pastDeadZone(0.2) == .zero)
    #expect(SIMD2<Float>.zero.pastDeadZone(0) == .zero)

    let edge = SIMD2<Float>(0.21, 0).pastDeadZone(0.2)
    #expect(edge.x > 0 && edge.x < 0.02)

    // A square gate can report more than one unit on the diagonal.
    for full in [SIMD2<Float>(1, 0), SIMD2(0, -1), SIMD2(1, 1)] {
        let tilt = full.pastDeadZone(0.2)
        #expect(abs(simd_length(tilt) - 1) < 1e-6)
        #expect(simd_dot(tilt, full) > 0)
    }
}

@Test func actionStaysHeldUntilEveryDeviceLetsGo() {
    enum Device { case keyboard, gamepad }

    var held = HeldInputs<Device, Control>()
    let changes = [
        held.set(.forward, down: true, from: .keyboard),
        held.set(.forward, down: true, from: .gamepad),
        held.set(.forward, down: true, from: .gamepad),
        held.set(.forward, down: false, from: .keyboard),
    ]
    #expect(changes == [true, false, false, false])
    #expect(held.actions == [.forward])

    let released = held.set(.forward, down: false, from: .gamepad)
    let repeated = held.set(.forward, down: false, from: .gamepad)
    #expect(released && !repeated && held.actions.isEmpty)

    held.set(.left, down: true, from: .keyboard)
    held.removeAll()
    let late = held.set(.left, down: false, from: .keyboard)
    #expect(!late && !held.contains(.left))
}
