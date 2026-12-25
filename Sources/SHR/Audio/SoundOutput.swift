import AVFAudio
import OSLog

/// A sound the system refused to prepare or play.
struct SoundFailure: LocalizedError {
    let sound: String
    let reason: String

    var errorDescription: String? {
        "Some sounds cannot be played. First failure: \(sound). \(reason)"
    }
}

/// Starts, stops and pauses the players of one location.
///
/// Sounds are optional for the game, so a failure never interrupts it. Each
/// failed sound is logged once and the first one is reported to the player.
@MainActor
final class SoundOutput {
    private static let log = Logger(subsystem: "local.atomic.shr", category: "audio")

    var isPaused = false {
        didSet {
            guard isPaused != oldValue else { return }

            if isPaused {
                active.removeAll { !$0.isPlaying }
                for player in active { player.pause() }
            } else {
                for player in active { player.play() }
            }
        }
    }
    /// Tests run the whole game, often several at once. None of them may reach the speakers.
    let isMuted: Bool
    private var active: [AVAudioPlayer] = []
    private var failed = Set<String>()
    private let onFailure: (SoundFailure) -> Void

    init(isMuted: Bool = false, onFailure: @escaping (SoundFailure) -> Void) {
        self.isMuted = isMuted
        self.onFailure = onFailure
    }

    func player(for wave: Data, named name: String) -> AVAudioPlayer? {
        attempt(name) { try AVAudioPlayer(data: wave) }
    }

    /// Continues from the player's current time. A paused output keeps the
    /// player ready and starts it on resume.
    func play(_ player: AVAudioPlayer?, named name: String) {
        guard let player, !isMuted else { return }

        active.removeAll { $0 === player || !(isPaused || $0.isPlaying) }
        active.append(player)
        if !isPaused && !player.play() { report(name, reason: "The player did not start.") }
    }

    func stop(_ player: AVAudioPlayer?) {
        guard let player else { return }

        player.stop()
        active.removeAll { $0 === player }
    }

    /// Runs an audio operation and reports its error under the sound's name.
    @discardableResult
    func attempt<Value>(_ name: String, _ operation: () throws -> Value) -> Value? {
        do {
            return try operation()
        } catch {
            report(name, reason: error.localizedDescription)
            return nil
        }
    }

    /// Logs the first failure of a sound, and tells the player about the first of all.
    func report(_ name: String, reason: String) {
        guard failed.insert(name).inserted else { return }

        Self.log.error("Cannot play \(name, privacy: .public): \(reason, privacy: .public)")
        if failed.count == 1 { onFailure(SoundFailure(sound: name, reason: reason)) }
    }
}
