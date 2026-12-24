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
    /// How much of the song `Bgm_LayersUpdate` takes away under the noise of the radio and in a menu, in Q12.
    private static let radioLowering = 3072, menuLowering = 2048
    private static let loudest = 127
    /// `volumeBgm` at full volume.
    private static let loudestSequence = 40
    /// How much `SD_Call(23)` takes from the sequence at every update.
    private static let fadeOutStep = 2

    /// Whether the song is on. It stays so under a volume of zero.
    private(set) var isSounding = false
    /// Q12 for each layer.
    private(set) var volumes = [Int](repeating: 0, count: count)
    private var phase = Phase.playing
    private var isFadingOut = false
    private var limits = MusicCue.fullLimits
    /// The ninth entry of `bgmLayerVolumes`, Q12 that the song as a whole lacks.
    private var lowering = 0
    /// Follows ``sequenceTarget`` by one step an update.
    private var sequenceVolume = loudestSequence
    private var sequenceTarget = loudestSequence

    /// Nil while no song is on.
    var mix: MusicMix? {
        guard isSounding else { return nil }

        let layers = volumes.enumerated().map { layer, volume in
            layer == Self.songLayer || phase != .playing ? 0 : Self.level(volume, limit: limits[layer])
        }
        return MusicMix(layers: layers, sequence: (sequenceVolume * Self.loudest) >> 7)
    }

    /// `SD_Call(23)`. The song fades out by itself and ends.
    mutating func fadeOut() { isFadingOut = isSounding }

    /// - Parameters:
    ///   - isChanging: Whether another song waits for this one to end.
    mutating func update(_ request: MusicCue, in scene: MusicScene, isChanging: Bool = false) {
        var cue = scene.isDead ? request.afterDeath : request
        if isChanging { cue = cue.ending }
        if cue.startsAtOnce { startAtOnce() }

        limits = cue.limits
        for layer in volumes.indices { fade(layer, cue: cue, raw: scene.raw) }
        lower(cue, in: scene, isChanging: isChanging)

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
            lowering = 0
            phase = .playing
        case .playing:
            guard isReady else {
                silence()
                phase = .starting
                return
            }

            let volume = (volumes[Self.songLayer] * (Self.fullVolume - lowering)) >> 12
            sequenceTarget =
                Self.level(volume, limit: limits[Self.songLayer]) * Self.loudestSequence / Self.loudest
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

    /// The song as a whole gives way to the radio and to menus. It takes four seconds from full volume to none.
    private mutating func lower(_ cue: MusicCue, in scene: MusicScene, isChanging: Bool) {
        let isUnderRadio = cue.isLowered || scene.hasRadioNoise && !cue.ignoresRadio
        let target =
            isChanging
            ? Self.fullVolume
            : isUnderRadio ? Self.radioLowering : scene.isInMenu && !cue.ignoresMenus ? Self.menuLowering : 0
        let step = scene.raw >> 2
        lowering += min(step, max(-step, target - lowering))
    }

    /// The incubus does not wait for the usual fade of the song.
    private mutating func startAtOnce() {
        guard isSounding else { return start() }

        volumes[Self.songLayer] = Self.fullVolume
        volumes[1] = Self.fullVolume >> 7
    }

    private mutating func silence() {
        for layer in volumes.indices { volumes[layer] = 0 }
        lowering = 0
    }

    /// `limit` is what stays of 128.
    private static func level(_ volume: Int, limit: Int) -> Int {
        min(loudest, (min(loudest, (volume * loudest) >> 12) * limit) >> 7)
    }
}
