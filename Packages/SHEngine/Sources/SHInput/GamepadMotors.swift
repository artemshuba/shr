import CoreHaptics
import GameController

/// The two motors in the handles of a controller: a heavy one on the left, a light one on the right.
///
/// A controller without them, or one that fails, stays still.
@MainActor
final class GamepadMotors {
    /// The heavy motor hums, the light one buzzes.
    private static let heavySharpness: Float = 0.1, lightSharpness: Float = 0.9

    private let heavy, light: GamepadMotor?

    init(_ controller: GCController) {
        let haptics = controller.haptics
        heavy = haptics.flatMap { GamepadMotor(in: $0, at: .leftHandle, sharpness: Self.heavySharpness) }
        light = haptics.flatMap { GamepadMotor(in: $0, at: .rightHandle, sharpness: Self.lightSharpness) }
    }

    /// Both from 0 to 1.
    func run(heavy: Float, light: Float) {
        self.heavy?.run(at: heavy)
        self.light?.run(at: light)
    }
}
