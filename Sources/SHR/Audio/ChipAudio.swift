import SH1Assets
import SH1Game
import SHCore

/// Plays the song and every effect of a location through one model of the sound chip.
///
/// Commands wait for ``commit(camera:)``, which ends each update of the game.
@MainActor
final class ChipAudio {
    /// Holds every voice and the reverb in place.
    var isPaused = false {
        didSet {
            guard isPaused != oldValue else { return }

            if isPaused { device?.pause() } else { startIfNeeded() }
        }
    }
    /// The chip plays on from the same place in the new style.
    var style: SoundStyle {
        didSet {
            guard style != oldValue else { return }

            device?.close()
            device = makeDevice()
            startIfNeeded()
        }
    }

    /// Holds from the next ``commit(camera:)`` on, also for the song that is on.
    var levels = SoundLevels()
    /// How loud everything is, up to ``MasterVolume/full``. Holds from the next ``commit(camera:)`` on as well.
    var master = MasterVolume.full

    private(set) var device: (any ChipOutput)?

    private let output: SoundOutput
    private let player: ChipPlayer
    private var commands = ChipCommands()
    /// What the chip has been told. Nil after a start.
    private var isMono: Bool?, sentMaster: Int?
    /// Something has sounded since the start or the last ``stop()``.
    private var hasSounded = false
    /// Whether the output has to run. A positioned one can take half a second to start, so it always does.
    private var needsDevice: Bool { hasSounded || style == .enhanced }

    /// Nil if the system cannot play sounds.
    ///
    /// - Parameters:
    ///   - songs: There is at least one.
    ///   - mix: What the first song begins with.
    ///   - last: The sound of the location before this one. The same song plays on.
    init?(songs: [MapMusic], mix: MusicMix?, after last: ChipAudio? = nil, style: SoundStyle, output: SoundOutput) {
        self.output = output
        self.style = style
        player = ChipPlayer(songs, chip: last?.player.continued(with: songs, mix: mix))
        device = makeDevice()
        guard device != nil else { return nil }
    }

    /// Nil if the location has no sounds, or if the system cannot play them.
    convenience init?(
        map: MapScene, mix: MusicMix?, after last: ChipAudio?, style: SoundStyle = .original, output: SoundOutput
    ) {
        guard map.sounds != nil else { return nil }

        let songs = map.songs.isEmpty ? [.silence(at: map.location)] : map.songs
        self.init(songs: songs, mix: mix, after: last, style: style, output: output)
    }

    /// Sets the volumes of a song. Its first mix starts it, and nil ends it.
    func apply(_ mix: MusicMix?) {
        commands.apply(mix)
        if mix != nil { hasSounded = true }
    }

    /// - Parameter id: Names the effect for ``update(_:mix:)`` and ``release(_:)``.
    func play(_ effect: SoundEffect, id: Int? = nil, mix: CombatMix) {
        perform { $0.play(effect, id: id, mix: mix) }
    }

    func update(_ id: Int, mix: CombatMix) {
        commands.update(id, mix: mix)
    }

    /// Lets an effect fade out as its envelope says.
    func release(_ id: Int) {
        commands.release(id)
    }

    /// Runs several commands at once and starts the output.
    func perform(_ change: (inout ChipCommands) -> Void) {
        change(&commands)
        hasSounded = true
    }

    /// Hands the commands of an update to the chip.
    /// - Parameter camera: Where the picture is seen from.
    func commit(camera: CameraPose) {
        var list = commands.list.map(levels.applied)
        commands = ChipCommands()
        if isMono != levels.isMono {
            isMono = levels.isMono
            list.insert(.mono(levels.isMono), at: 0)
        }
        if sentMaster != master {
            sentMaster = master
            list.insert(.master(master), at: 0)
        }

        let prepared = device?.prepare(list, batch: player.nextBatch, camera: camera) ?? list
        player.send(prepared, hold: device?.hold ?? 0)
        startIfNeeded()
    }

    /// Silences everything. The next mix starts the song from the beginning.
    func stop() {
        commands = ChipCommands()
        guard hasSounded else { return }

        hasSounded = false
        isMono = nil
        sentMaster = nil
        device?.rest()
        player.rewind()
    }

    private func startIfNeeded() {
        guard needsDevice, !isPaused, let device, !device.isRunning, !device.hasFailed else { return }

        device.start()
    }

    private func makeDevice() -> (any ChipOutput)? {
        switch style {
        case .original: output.attempt("sound chip") { try StereoOutput(player, output: output) }
        case .enhanced: output.attempt("positioned sound") { try PlacedOutput(player, output: output) }
        }
    }
}
