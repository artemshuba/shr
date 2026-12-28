import SHCore
import simd

/// The directions of a controller in the ``QuickMenu``, again and again while one is held.
struct PadSteering {
    /// Seconds until a direction repeats, and between two repeats: those of the other menus.
    private static let firstRepeat = 0.5, nextRepeat = 0.06
    /// How far the stick has to tilt.
    private static let tilt: Float = 0.5

    private var way: QuickMenuKey?
    private var wait = 0.0

    /// - Returns: The direction that counts now, if any.
    mutating func update(_ pad: GamepadState, seconds: Double) -> QuickMenuKey? {
        let next = Self.way(of: pad)
        guard next == way else {
            way = next
            wait = Self.firstRepeat
            return next
        }

        wait -= seconds
        guard wait <= 0 else { return nil }

        wait = Self.nextRepeat
        return next
    }

    private static func way(of pad: GamepadState) -> QuickMenuKey? {
        let buttons: [(GamepadButton, QuickMenuKey)] = [
            (.up, .up), (.down, .down), (.left, .left), (.right, .right),
        ]
        if let button = buttons.first(where: { pad.buttons.contains($0.0) }) { return button.1 }

        let stick = pad.leftStick, size = simd_abs(stick)
        guard size.max() > tilt else { return nil }

        return size.y >= size.x ? (stick.y > 0 ? .up : .down) : (stick.x > 0 ? .right : .left)
    }
}
