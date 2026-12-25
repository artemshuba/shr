import AtomicBase
import AtomicSound
import SH1Game
import SHCore
import simd

/// Plays each effect from its place in the world, through Atomic.
///
/// The volumes stay those of the original, which already fade with the distance. The song, the reverb of the
/// chip and the sounds without a place stay in plain stereo.
@MainActor
final class PlacedOutput: ChipOutput {
    private static let name = "positioned sound"
    /// The system moves a source a little after it was told to. A sound that starts sooner is heard from the last place
    /// of its slot first, as if somebody else made it. Measured with the built-in output: 30 ms were always enough and
    /// 20 ms were not.
    private static let holdSeconds = 0.04

    let hold = Int(holdSeconds * Double(SoundChip.sampleRate))
    var isRunning: Bool { device.state == .running }
    var hasFailed: Bool {
        if case .failed = device.state { true } else { false }
    }
    /// The stereo sound, then the slots.
    let group: SoundGroup

    private let player: ChipPlayer
    private let device: AtomicSound.SoundOutput
    private let clock = ContinuousClock()
    private let origin = ContinuousClock.now
    private var slots = SoundSlots()

    init(_ player: ChipPlayer, output: SoundOutput) throws {
        self.player = player
        device = AtomicSound.SoundOutput(mode: output.isMuted ? .muted : .device) { failure in
            output.report(Self.name, reason: failure.localizedDescription)
        }
        group = try device.makeGroup(
            sampleRate: Double(SoundChip.sampleRate),
            placements: [.stereo] + Array(repeating: .positioned(.none), count: SoundSlots.count),
            render: Self.renderer(of: player))
        // The chip has its own reverb.
        for source in group.sources { source.reverbSend = 0 }
        group.play()
    }

    func start() {
        device.start()
    }

    func pause() {
        device.pause()
    }

    /// The device stays open, since opening it takes a while.
    func rest() {
        if hasFailed { device.stop() }
    }

    func close() {
        device.stop()
    }

    /// Moves the sources before their sounds start, which wait for ``hold``.
    func prepare(_ commands: [ChipCommand], batch: Int, camera: CameraPose) -> [ChipCommand] {
        let time = (clock.now - origin) / .seconds(1), progress = player.progress
        slots.refresh(sounding: progress.soundingSlots, completed: progress.batch, at: time)
        let (placed, places) = slots.place(commands, batch: batch, at: time)
        for (slot, place) in places { group.sources[slot + 1].position = Self.vector(place) }

        let view = CameraView(camera)
        device.listener.position = Self.vector(view.eye)
        device.listener.forward = Self.vector(view.forward)
        device.listener.up = Self.vector(view.up)
        device.update()
        return placed
    }

    /// Built outside the main actor: the audio thread calls the result.
    private nonisolated static func renderer(of player: ChipPlayer) -> @Sendable (SoundGroupBlock) -> Void {
        { block in
            player.render(left: block[0, 0], right: block[0, 1]) { block[$0 + 1] }
        }
    }

    private static func vector(_ value: SIMD3<Float>) -> Vector3 {
        Vector3(value.x, value.y, value.z)
    }
}
