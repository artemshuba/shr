import Foundation

/// The song of a map and how its channels group into layers.
///
/// A layer is a set of channels that the map fades in and out together while the whole
/// song keeps playing. EUR bodyprog/sound/song_control.c and sd_call.c.
package struct MapMusic: Sendable {
    /// Channels that a layer can own. `Sd_MidiChannelsVolumeSet` never reaches the last one.
    package static let channelCount = 15
    /// `g_Sd_SongLayerChannels[2]` in SLES-01514 BODYPROG.BIN, the layer of each channel.
    /// Channels of layer 0 keep the volume that the song gives them.
    private static let crashSiteLayers = [0, 2, 2, 2, 0, 4, 3, 6, 6, 5, 6, 1, 1, 1, 0]
    /// `g_Sd_ReverbDepths[0]`, set by load task 170 for the ambience of MAP0_S00.
    private static let crashSiteReverb = 20
    /// `g_Sd_ReverbDepths[1]`, for the ambience of MAP0_S01.
    private static let cafeReverb = 10
    /// `g_Sd_ReverbDepths[6]`, set by load task 176 for the ambience of MAP1_S05.
    private static let boilerRoomReverb = 60

    package let score: MusicScore
    package let bank: SoundBank
    package let channelLayers: [Int]
    /// The volume of the reverb, up to 127.
    package let reverbDepth: Int

    /// Every channel and program of the score must fit the bank.
    package init(score: MusicScore, bank: SoundBank, channelLayers: [Int], reverbDepth: Int) throws {
        guard channelLayers.count == Self.channelCount else { throw FormatError("Invalid music layers.") }

        for case .program(let program) in score.tracks.joined().map(\.action) {
            guard bank.programs.indices.contains(program) else { throw FormatError("Missing music program.") }
        }
        self.score = score
        self.bank = bank
        self.channelLayers = channelLayers
        self.reverbDepth = reverbDepth
    }
}

extension MapMusic {
    /// MAP0_S00 asks for `BgmCmd_Track3`: `g_BgmTaskLoad` 33 loads B.KDT with B.VAB, and
    /// `g_BgmChannelSetTask` 0x302 starts it with the layers of row 2.
    static func crashSite(in library: Library) throws -> MapMusic {
        try MapMusic(
            score: MusicScore(library.file("SND/B.KDT")), bank: SoundBank(library.file("SND/B.VAB")),
            channelLayers: crashSiteLayers, reverbDepth: crashSiteReverb)
    }

    /// MAP0_S01 has `BgmCmd_Track9` while Harry talks to Cybil and `BgmCmd_Track30` for the fight, neither of them with
    /// layers. It asks for a third one after the fight, but keeps it silent.
    static func cafe(in library: Library) throws -> [MapMusic] {
        try ["E", "T2"].map { name in
            try MapMusic(
                score: MusicScore(library.file("SND/\(name).KDT")), bank: SoundBank(library.file("SND/\(name).VAB")),
                channelLayers: [Int](repeating: 0, count: channelCount), reverbDepth: cafeReverb)
        }
    }

    /// The reverb of MAP0_S00 without its song, for Combat Test.
    package static let silentCrashSite = MapMusic(silentWithReverb: crashSiteReverb)

    /// The reverb of a map that plays no song.
    package static func silence(at location: Location) -> MapMusic {
        location == .boilerRoom ? MapMusic(silentWithReverb: boilerRoomReverb) : silentCrashSite
    }

    private init(silentWithReverb depth: Int) {
        score = MusicScore(tracks: [])
        bank = SoundBank(volume: 0, pan: 0, programs: [], samples: [])
        channelLayers = [Int](repeating: 0, count: Self.channelCount)
        reverbDepth = depth
    }
}
