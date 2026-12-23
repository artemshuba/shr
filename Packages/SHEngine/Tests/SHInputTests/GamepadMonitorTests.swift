import GameController
import SHCore
import Testing
@testable import SHInput

/// Snapshots stand in for hardware, so these run with or without a controller attached.
@MainActor private func gamepad(
    _ change: (GCExtendedGamepad) -> Void = { _ in }
) throws -> (controller: GCController, pad: GCExtendedGamepad) {
    let controller = GCController.withExtendedGamepad()
    let pad = try #require(controller.extendedGamepad)
    change(pad)
    return (controller, pad)
}

@MainActor @Test func monitorTranslatesEveryControl() throws {
    let monitor = GamepadMonitor()
    let (controller, pad) = try gamepad()
    monitor.follow(controller)

    pad.leftThumbstick.setValueForXAxis(0.5, yAxis: -1)
    pad.rightThumbstick.setValueForXAxis(-0.25, yAxis: 0.75)
    pad.dpad.setValueForXAxis(-1, yAxis: 1)
    pad.rightTrigger.setValue(0.6)
    pad.leftTrigger.setValue(0.4)
    let faces = [pad.buttonA, pad.buttonX, pad.leftShoulder, pad.buttonMenu]
    for button in faces { button.setValue(1) }
    pad.valueChangedHandler?(pad, pad.buttonA)

    #expect(monitor.state.leftStick == [0.5, -1] && monitor.state.rightStick == [-0.25, 0.75])
    #expect(monitor.state.buttons == [.left, .up, .rightTrigger, .south, .west, .leftShoulder, .menu])
}

@MainActor @Test func monitorReportsChangesOnce() throws {
    let monitor = GamepadMonitor()
    let (controller, pad) = try gamepad()
    monitor.follow(controller)
    var changes: [(GamepadState, GamepadState)] = []
    monitor.onChange = { changes.append(($0, $1)) }

    pad.buttonB.setValue(1)
    pad.valueChangedHandler?(pad, pad.buttonB)
    pad.valueChangedHandler?(pad, pad.buttonB)
    #expect(changes.count == 1 && changes.last?.1.pressed(since: GamepadState()) == [.east])

    monitor.release()
    monitor.release()
    #expect(changes.count == 2 && monitor.state == GamepadState())
}

@MainActor @Test func switchingControllersReleasesTheOldOne() throws {
    let monitor = GamepadMonitor()
    let (first, pad) = try gamepad { $0.buttonA.setValue(1) }
    monitor.follow(first)
    pad.valueChangedHandler?(pad, pad.buttonA)
    #expect(monitor.state.buttons == [.south])

    monitor.follow(try gamepad().controller)
    #expect(monitor.state == GamepadState() && pad.valueChangedHandler == nil)

    monitor.follow(nil)
    #expect(monitor.name == nil && monitor.symbolName(for: .south) == nil)
}
