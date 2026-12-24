/// Fades the layers of a song, one PAL frame at a time.
///
/// EUR bodyprog/events/bgm_update.c `Bgm_LayersUpdate`, with `Sd_MidiChannelsVolumeSet` and
/// the volume ramp of `Sd_TaskPoolExecute` from sound/sd_call.c. The volumes round down on every
/// update, so the length of a fade depends on the frame rate. A voice sets `volumeBgm` to 24 once, but the
/// next update of the layers takes that back, so it never lowers the song.
struct MusicLayers: Sendable {
    /// `g_Bgm_ChannelSetProcessState`, from 3 down to 0. The song needs a few updates to start.
    private enum Phase {
        case starting
        case started
        case settled
        case playing
    }

    private static let count = 8
    /// Layer 0 is the song as a whole. It stays on while the map keeps its music alive.
    private static let songLayer = 0
    /// Q12(1).
    private static let fullVolume = 4096
    private static let loudest = 127
    /// `volumeBgm` at full volume.
    private static let loudestSequence = 40
    /// How much `SD_Call(23)` takes from the sequence at every update.
    private static let fadeOutStep = 2

    /// Whether the song is on. It stays so under a volume of zero.
    private(set) var isSounding = false
    private var phase = Phase.playing
    private var isFadingOut = false
    /// Q12 for each layer.
    private var volumes = [Int](repeating: 0, count: count)
    /// Follows ``sequenceTarget`` by one step an update.
    private var sequenceVolume = loudestSequence
    private var sequenceTarget = loudestSequence

    /// Nil while no song is on.
    var mix: MusicMix? {
        guard isSounding else { return nil }

        let layers = volumes.enumerated().map { layer, volume in
            layer == Self.songLayer || phase != .playing ? 0 : Self.level(volume)
        }
        return MusicMix(layers: layers, sequence: (sequenceVolume * Self.loudest) >> 7)
    }

    /// `SD_Call(23)`. The song fades out by itself and ends.
    mutating func fadeOut() { isFadingOut = isSounding }

    /// `raw` is the length of the frame in Q12 seconds.
    mutating func update(_ cue: MusicCue, raw: Int) {
        for layer in volumes.indices { fade(layer, cue: cue, raw: raw) }

        if volumes.contains(where: { $0 != 0 }) {
            advance()
        } else if cue.endsSong {
            if phase != .starting { stop() }
        } else if phase == .playing {
            advance()
        }
        moveSequence()
    }

    /// The song goes through its states only while something of it is to be heard.
    private mutating func advance() {
        // A song that fades out counts as gone.
        let isReady = isSounding && !isFadingOut
        switch phase {
        case .starting:
            silence()
            phase = isReady ? .playing : .started
            if !isReady { start() }
        case .started:
            silence()
            phase = .settled
        case .settled:
            // `Bgm_LayerGlobalVariablesUpdate` takes the volumes of the channels. Every song
            // has set them to zero by now.
            for layer in volumes.indices where layer != Self.songLayer { volumes[layer] = 0 }
            phase = .playing
        case .playing:
            guard isReady else {
                silence()
                phase = .starting
                return
            }

            sequenceTarget = Self.level(volumes[Self.songLayer]) * Self.loudestSequence / Self.loudest
        }
    }

    /// `Sd_SetupBgmMidiChannels`.
    private mutating func start() {
        isSounding = true
        isFadingOut = false
        sequenceVolume = Self.loudestSequence
        sequenceTarget = Self.loudestSequence
    }

    /// `SD_Call(18)`.
    private mutating func stop() {
        phase = .starting
        isSounding = false
        isFadingOut = false
    }

    private mutating func moveSequence() {
        guard !isFadingOut else {
            sequenceVolume = max(0, sequenceVolume - Self.fadeOutStep)
            sequenceTarget = sequenceVolume
            if sequenceVolume == 0 {
                isSounding = false
                isFadingOut = false
            }
            return
        }

        if sequenceVolume != sequenceTarget { sequenceVolume += (sequenceTarget - sequenceVolume).signum() }
        if abs(sequenceVolume - sequenceTarget) == 1 { sequenceVolume = sequenceTarget }
    }

    private mutating func fade(_ layer: Int, cue: MusicCue, raw: Int) {
        let isOn = layer == Self.songLayer ? cue.hasSong : cue.layers.contains(layer)
        let target = isOn ? Self.fullVolume : 0
        let step = (raw * cue.fadeSpeed) >> (isOn ? 11 : 12)
        volumes[layer] += min(step, max(-step, target - volumes[layer]))
    }

    private mutating func silence() {
        for layer in volumes.indices { volumes[layer] = 0 }
    }

    private static func level(_ volume: Int) -> Int {
        min(loudest, (volume * loudest) >> 12)
    }
}
