/// Fades the layers of a song, one PAL frame at a time.
///
/// EUR bodyprog/events/bgm_update.c `Bgm_LayersUpdate`, with `Sd_MidiChannelsVolumeSet` and
/// the volume ramp of `Sd_TaskPoolExecute` from sound/sd_call.c. The volumes round down on every
/// update, so the length of a fade depends on the frame rate. Radio noise, menus and muting,
/// which duck the whole song, have no counterpart in the story part of SHR.
struct MusicLayers: Sendable {
    /// `g_Bgm_ChannelSetProcessState`. The song needs a few updates to start.
    private enum Phase {
        case silent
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

    private var phase = Phase.silent
    /// Q12 for each layer.
    private var volumes = [Int](repeating: 0, count: count)
    /// Follows ``sequenceTarget`` by one step an update.
    private var sequenceVolume = loudestSequence
    private var sequenceTarget = loudestSequence

    /// Nil until the song starts.
    var mix: MusicMix? {
        guard phase != .silent && phase != .starting else { return nil }

        let layers = volumes.enumerated().map { layer, volume in
            layer == Self.songLayer || phase != .playing ? 0 : Self.level(volume)
        }
        return MusicMix(layers: layers, sequence: (sequenceVolume * Self.loudest) >> 7)
    }

    /// `raw` is the length of the frame in Q12 seconds.
    mutating func update(_ cue: MusicCue, raw: Int) {
        for layer in volumes.indices { fade(layer, cue: cue, raw: raw) }

        switch phase {
        case .silent:
            silence()
            phase = .starting
        case .starting:
            silence()
            phase = .started
        case .started:
            silence()
            phase = .settled
        case .settled:
            // `Bgm_LayerGlobalVariablesUpdate` takes the volumes of the channels. Every song
            // has set them to zero by now.
            for layer in volumes.indices where layer != Self.songLayer { volumes[layer] = 0 }
            phase = .playing
        case .playing:
            sequenceTarget = Self.level(volumes[Self.songLayer]) * Self.loudestSequence / Self.loudest
        }

        if sequenceVolume != sequenceTarget { sequenceVolume += (sequenceTarget - sequenceVolume).signum() }
        if abs(sequenceVolume - sequenceTarget) == 1 { sequenceVolume = sequenceTarget }
    }

    private mutating func fade(_ layer: Int, cue: MusicCue, raw: Int) {
        let isOn = layer == Self.songLayer || cue.layers.contains(layer)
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
