import Foundation

/// Every song, sound bank and effect of the game, as the tables of its main program list them.
///
/// EUR bodyprog/sound/sd_dat.c and song_control.c. BODYPROG.BIN of SLES-01514 holds all of them, so a map only has to
/// know its numbers.
package struct SoundCatalog: Sendable {
    /// `s_MapOverlayHdr`, which starts four bytes into every map.
    package struct MapHeader: Sendable, Equatable {
        private static let songOffset = 0x18, ambienceOffset = 0x19
        /// `BgmCmd_UpdateLayers` and `BgmCmd_UpdateTrack` name no song.
        private static let firstSong = 2

        /// Nil if a function of the map chooses among several songs.
        package let song: Int?
        package let ambience: Int

        package init(overlay: Data) throws {
            try overlay.check(Self.songOffset, 2)
            let command = overlay.u8(Self.songOffset)
            song = command < Self.firstSong ? nil : command
            ambience = overlay.u8(Self.ambienceOffset)
        }
    }

    /// The bank of an effect, `e_AudioType`.
    package enum Bank: Int, Sendable {
        /// BASE.VAB, always loaded.
        case common = 0
        /// Follows Harry's weapon.
        case weapon
        /// Follows the map.
        case ambience
    }

    /// A row of `g_Vab_InfoTable`.
    package struct Effect: Sendable, Equatable {
        package let bank: Bank
        package let program, note: Int
        /// How much of the volume goes away. Zero or less.
        package let trim: Int
    }

    /// Byte offsets in the decoded program.
    private enum Table {
        /// `g_BgmTaskLoad`, `g_BgmChannelSetTask` and `g_AmbienceTaskLoad`, each of 16-bit commands.
        static let songs = 0x83d54, songLayers = 0x83da8, ambiences = 0x83dfc
        /// `g_AudioData`, twelve bytes a file.
        static let files = 0x84554, fileSize = 12, fileCount = 127
        /// The place of the sector in a row of `g_AudioData`.
        static let sector = 8
        static let reverbDepths = 0x84b48, reverbDepthCount = 35
        /// `g_Sd_SongLayerChannels`, sixteen channels a row.
        static let layers = 0x84b6c, layerRow = 16, layerRowCount = 41
        /// `g_Vab_InfoTable`, a row of six bytes for each ID.
        static let effects = 0x87010, effectSize = 6
        static let end = effects + effectSize * SoundCatalog.effectCount
    }

    private enum EffectRow {
        static let program = 2, bank = 3, note = 4, trim = 5
    }

    /// `BgmCmd_Track2` to `BgmCmd_Track41`.
    package static let songs = 2...41
    package static let ambiences = 1...39
    /// The first SFX ID, which stands for no sound.
    package static let firstEffect = 1280
    package static let effectCount = 420

    /// `Sd_KdtLoad` and the command that `Sd_KdtLoad_TaskAdd` gives for the bank count from different rows.
    private static let scoreRow = 54, songBankRow = 13
    /// `Sd_VabLoad` counts from this command.
    private static let firstBankCommand = 160
    /// The commands that also set the reverb.
    private static let firstReverbCommand = 170
    /// `SD_TASK_CHANNEL_SET`.
    private static let layerCommand = 0x300

    private let program: Data

    /// - Parameter program: BODYPROG.BIN as it is on the disc.
    init(_ program: Data) throws {
        self.program = Self.decode(program)
        try self.program.check(0, Table.end)
        // The first and the last song, and the first ambience after the title.
        guard self.program.u16(Table.songs + 2 * Self.songs.lowerBound) == 32,
            self.program.u16(Table.songs + 2 * Self.songs.upperBound) == 63,
            self.program.u16(Table.ambiences + 2 * 2) == Self.firstReverbCommand
        else { throw FormatError("Unexpected sound tables.") }
    }
}

extension SoundCatalog {
    /// The sectors of the files that make up a song, and the layer of each channel.
    func song(_ number: Int) throws -> (score: Int, bank: Int, channelLayers: [Int]) {
        guard Self.songs.contains(number) else { throw FormatError("Unknown song \(number).") }

        let load = program.u16(Table.songs + 2 * number)
        let row = program.u16(Table.songLayers + 2 * number) - Self.layerCommand
        guard (0..<Table.layerRowCount).contains(row) else { throw FormatError("Invalid layers of song \(number).") }

        let channels = Table.layers + Table.layerRow * row
        return (
            try sector(ofFile: Self.scoreRow + load), try sector(ofFile: Self.songBankRow + load),
            (0..<MapMusic.channelCount).map { program.u8(channels + $0) }
        )
    }

    /// The sector of the bank that a map loads for its effects, and the depth of its reverb.
    ///
    /// The title's bank leaves the reverb as it is.
    func ambience(_ number: Int) throws -> (bank: Int, reverbDepth: Int?) {
        guard Self.ambiences.contains(number) else { throw FormatError("Unknown ambience \(number).") }

        let load = program.u16(Table.ambiences + 2 * number), reverb = load - Self.firstReverbCommand
        let depth = (0..<Table.reverbDepthCount).contains(reverb) ? program.u8(Table.reverbDepths + reverb) : nil
        return (try sector(ofFile: load - Self.firstBankCommand), depth)
    }

    /// Nil for an ID that plays nothing.
    package func effect(_ id: Int) throws -> Effect? {
        guard (0..<Self.effectCount).contains(id - Self.firstEffect) else { throw FormatError("Unknown sound \(id).") }

        let row = Table.effects + Table.effectSize * (id - Self.firstEffect)
        let note = program.u8(row + EffectRow.note)
        guard note != 0 else { return nil }
        guard let bank = Bank(rawValue: program.u8(row + EffectRow.bank)) else {
            throw FormatError("Unknown bank of sound \(id).")
        }

        return Effect(
            bank: bank, program: program.u8(row + EffectRow.program), note: note,
            trim: program.i8(row + EffectRow.trim))
    }

    private func sector(ofFile row: Int) throws -> Int {
        guard (0..<Table.fileCount).contains(row) else { throw FormatError("Unknown sound file.") }

        return program.u32(Table.files + Table.fileSize * row + Table.sector)
    }

    /// `Fs_DecryptOverlay`. Every word is masked with the next state of a generator.
    private static func decode(_ data: Data) -> Data {
        var mask: UInt32 = 0
        var result = [UInt8]()
        result.reserveCapacity(data.count)
        for word in 0..<data.count / 4 {
            mask = (mask &+ 0x0130_9125) &* 0x03a4_52f7
            let value = UInt32(data.u32(4 * word)) ^ mask
            withUnsafeBytes(of: value.littleEndian) { result.append(contentsOf: $0) }
        }
        return Data(result)
    }
}
