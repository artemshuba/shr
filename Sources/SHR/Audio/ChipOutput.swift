import SH1Game
import SHCore

/// Carries the sound of a ``ChipPlayer`` to the device.
///
/// A failure is reported once. After that the output stays silent until ``rest()``.
@MainActor
protocol ChipOutput: AnyObject {
    var isRunning: Bool { get }
    var hasFailed: Bool { get }
    /// Frames that commands wait in the player after ``prepare(_:batch:camera:)``, until its changes can be heard.
    var hold: Int { get }

    /// Starts, or continues after ``pause()``.
    func start()
    /// Holds every voice and the reverb in place.
    func pause()
    /// The chip has been silenced, and may stay so for a while.
    func rest()
    /// Lets go of the device for good.
    func close()
    /// Prepares the output for commands that are about to reach the chip.
    /// - Parameters:
    ///   - batch: The number that the commands will have in the player.
    ///   - camera: Where the picture is seen from.
    /// - Returns: The commands to send.
    func prepare(_ commands: [ChipCommand], batch: Int, camera: CameraPose) -> [ChipCommand]
}
