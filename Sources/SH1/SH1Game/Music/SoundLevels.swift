/// What the player has chosen for the sound: Sd_GlobalVolumeSet and Sd_AudioSystemSet. Voices and movies always keep
/// their volume.
package struct SoundLevels: Equatable, Sendable {
    /// Lines that Sd_XaAudioPlay counts among the effects, and those that it plays more quietly.
    private static let effectLines: Set = [53, 56, 596, 597, 598, 600, 602, 606, 612, 614, 620, 657]
    private static let quietLines = [723: 50, 724: 40, 725: 50]
    /// `volumeXaToSet` of the others.
    private static let lineVolume = 84

    /// Q7, up to 128.
    package var music = 128, effects = 128
    package var isMono = false

    package init() {}

    package init(_ options: GameOptions) {
        music = options.heardMusicVolume ?? options.musicVolume
        effects = options.effectsVolume
        isMono = options.isMono
    }

    /// Demo_GameGlobalsUpdate plays a demo without music.
    package static func demo(_ options: GameOptions) -> Self {
        var levels = Self(options)
        levels.music = 0
        return levels
    }

    /// How loud a line is, from 0 to 1.
    /// - Parameter command: Its number for SD_Call.
    package func volume(ofLine command: Int) -> Float {
        Float(level(ofLine: command)) / Float(Self.lineVolume)
    }

    /// The same as the driver counts it: `volumeXaToSet`.
    func level(ofLine command: Int) -> Int {
        let line = command & 0xfff
        return Self.effectLines.contains(line)
            ? (Self.lineVolume * effects) >> 7 : Self.quietLines[line, default: Self.lineVolume]
    }

    /// The same command with the volumes that the player has chosen: Sd_BgmVolumeSet and Sd_SeVolumeGet.
    package func applied(to command: ChipCommand) -> ChipCommand {
        switch command {
        case .song(let mix): .song(mix?.scaled(by: music))
        case .play(let effect, let id, let mix, let slot):
            .play(effect, id: id, mix: mix.scaled(by: effects, isMono: isMono), slot: slot)
        case .update(let id, let mix, let pitchChange, let slot):
            .update(id, mix: mix.scaled(by: effects, isMono: isMono), pitchChange: pitchChange, slot: slot)
        case .release, .mono, .master: command
        }
    }
}
