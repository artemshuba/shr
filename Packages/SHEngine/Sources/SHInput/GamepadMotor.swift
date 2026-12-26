import CoreHaptics
import GameController

/// One motor of a controller, which runs at a level until it gets another one.
@MainActor
final class GamepadMotor {
    private let engine: CHHapticEngine
    private let sharpness: Float
    /// Nil while the motor stands still.
    private var player: (any CHHapticPatternPlayer)?
    private var level: Float = 0
    /// The system has given up on the motor.
    private var hasFailed = false

    /// - Parameter locality: The place of the motor. A controller that has none there uses its usual one.
    init?(in haptics: GCDeviceHaptics, at locality: GCHapticsLocality, sharpness: Float) {
        let place = haptics.supportedLocalities.contains(locality) ? locality : .default
        guard let engine = haptics.createEngine(withLocality: place) else { return nil }

        self.engine = engine
        self.sharpness = sharpness
        engine.playsHapticsOnly = true
        // The system stops an engine when another app comes to the front, and the next level starts it again.
        let forget: @Sendable () -> Void = { [weak self] in Task { @MainActor in self?.forgetPlayer() } }
        engine.resetHandler = forget
        engine.stoppedHandler = { _ in forget() }
    }

    func run(at level: Float) {
        guard level != self.level, !hasFailed else { return }

        self.level = level
        do {
            if level == 0 {
                try player?.stop(atTime: CHHapticTimeImmediate)
                player = nil
            } else if let player {
                let change = CHHapticDynamicParameter(
                    parameterID: .hapticIntensityControl, value: level, relativeTime: 0)
                try player.sendParameters([change], atTime: CHHapticTimeImmediate)
            } else {
                try start(at: level)
            }
        } catch {
            NSLog("The controller cannot vibrate: %@", error.localizedDescription)
            hasFailed = true
            player = nil
        }
    }

    private func start(at level: Float) throws {
        let event = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ], relativeTime: 0, duration: TimeInterval(GCHapticDurationInfinite))
        let change = CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: level, relativeTime: 0)
        try engine.start()
        let player = try engine.makePlayer(with: CHHapticPattern(events: [event], parameters: [change]))
        try player.start(atTime: CHHapticTimeImmediate)
        self.player = player
    }

    private func forgetPlayer() {
        player = nil
        level = 0
    }
}
