import Foundation
import GameController
import IOKit.pwr_mgt
import Observation
import SHCore

/// Follows the controller that the player used last.
///
/// Changes arrive on the main actor as they happen, so a tap shorter than a
/// frame is not lost. ``state`` keeps the latest snapshot for sticks and held
/// buttons. The system delivers no input while another app is in front.
@MainActor @Observable
public final class GamepadMonitor {
    public typealias ChangeHandler = @MainActor (_ previous: GamepadState, _ current: GamepadState) -> Void

    /// The display sleeps after minutes, so one report in this many seconds is enough.
    private static let activityInterval: Duration = .seconds(30)

    /// The product name of the controller in use, or nil without one.
    public private(set) var name: String?
    @ObservationIgnored public private(set) var state = GamepadState()
    @ObservationIgnored public var onChange: ChangeHandler?
    @ObservationIgnored private var controller: GCController?
    @ObservationIgnored private var motors: GamepadMotors?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var lastActivity: ContinuousClock.Instant?
    @ObservationIgnored private var activityID = IOPMAssertionID(0)

    public init() {
        let changes: [Notification.Name] = [
            .GCControllerDidConnect, .GCControllerDidDisconnect,
            .GCControllerDidBecomeCurrent, .GCControllerDidStopBeingCurrent,
        ]
        for change in changes {
            observers.append(
                NotificationCenter.default.addObserver(forName: change, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.followCurrent() }
                })
        }
        followCurrent()
    }

    isolated deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        controller?.extendedGamepad?.valueChangedHandler = nil
    }

    /// Lets go of everything until the controller reports again. Call this when
    /// the app loses focus, because the matching releases will not arrive.
    public func release() {
        update(to: GamepadState())
    }

    /// Makes the controller vibrate until the next call.
    ///
    /// - Parameters:
    ///   - heavy: The motor of the left handle, from 0 to 1.
    ///   - light: The one of the right handle.
    public func vibrate(heavy: Float, light: Float) {
        motors?.run(heavy: heavy, light: light)
    }

    /// The SF Symbol for a button as it is printed on the controller in use.
    public func symbolName(for button: GamepadButton) -> String? {
        // Reading the observed name refreshes views when the controller changes.
        guard name != nil, let pad = controller?.extendedGamepad else { return nil }

        return pad.element(for: button)?.sfSymbolsName
    }

    private func followCurrent() {
        let connected = GCController.controllers().first { $0.extendedGamepad != nil }
        let current = GCController.current
        follow(current?.extendedGamepad == nil ? connected : current)
    }

    func follow(_ next: GCController?) {
        guard next !== controller else { return }

        controller?.extendedGamepad?.valueChangedHandler = nil
        release()
        motors?.run(heavy: 0, light: 0)
        controller = next
        motors = next.map(GamepadMotors.init)
        name = next.map { $0.vendorName ?? $0.productCategory }

        guard let pad = next?.extendedGamepad else { return }

        // The system otherwise holds these back to recognize its own gestures.
        pad.buttonMenu.preferredSystemGestureState = .disabled
        pad.buttonOptions?.preferredSystemGestureState = .disabled
        pad.valueChangedHandler = { [weak self] pad, _ in
            MainActor.assumeIsolated { self?.read(pad) }
        }
    }

    private func read(_ pad: GCExtendedGamepad) {
        var next = state
        for button in GamepadButton.allCases {
            guard let element = pad.element(for: button) else { continue }

            switch button {
            case .leftTrigger, .rightTrigger: next.setTrigger(button, travel: element.value)
            default: next.set(button, down: element.isPressed)
            }
        }
        next.leftStick = SIMD2(pad.leftThumbstick.xAxis.value, pad.leftThumbstick.yAxis.value)
        next.rightStick = SIMD2(pad.rightThumbstick.xAxis.value, pad.rightThumbstick.yAxis.value)

        keepDisplayAwake()
        update(to: next)
    }

    private func update(to next: GamepadState) {
        guard next != state else { return }

        let previous = state
        state = next
        onChange?(previous, next)
    }

    /// Only the keyboard and the mouse reset the idle timer by themselves.
    private func keepDisplayAwake() {
        let now = ContinuousClock.now
        if let lastActivity, now - lastActivity < Self.activityInterval { return }

        lastActivity = now
        IOPMAssertionDeclareUserActivity("Game controller input" as CFString, kIOPMUserActiveLocal, &activityID)
    }
}

private extension GCExtendedGamepad {
    func element(for button: GamepadButton) -> GCControllerButtonInput? {
        switch button {
        case .south: buttonA
        case .east: buttonB
        case .west: buttonX
        case .north: buttonY
        case .up: dpad.up
        case .down: dpad.down
        case .left: dpad.left
        case .right: dpad.right
        case .leftShoulder: leftShoulder
        case .rightShoulder: rightShoulder
        case .leftTrigger: leftTrigger
        case .rightTrigger: rightTrigger
        case .leftStick: leftThumbstickButton
        case .rightStick: rightThumbstickButton
        case .menu: buttonMenu
        case .options: buttonOptions
        }
    }
}
