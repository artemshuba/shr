import Foundation

/// The song of a map and how its channels group into layers.
///
/// A layer is a set of channels that the map fades in and out together while the whole
/// song keeps playing. EUR bodyprog/sound/song_control.c and sd_call.c.
package struct MapMusic: Sendable {
    /// Channels that a layer can own. `Sd_MidiChannelsVolumeSet` never reaches the last one.
    package static let channelCount = 15
    /// `g_Sd_ReverbDepths[0]`, set by load task 170 for the ambience of MAP0_S00.
    private static let crashSiteReverb = 20
    /// `g_Sd_ReverbDepths[6]`, set by load task 176 for the ambience of MAP1_S05. Entry 19, which load task 189 sets for
    /// MAP4_S03, is the same.
    private static let arenaReverb = 60

    /// The `BgmCmd` of the song. Zero stands for none.
    package let number: Int
    package let score: MusicScore
    package let bank: SoundBank
    package let channelLayers: [Int]
    /// The volume of the reverb, up to 127.
    package let reverbDepth: Int

    /// - Parameter channelLayers: One for each of the ``channelCount`` channels.
    package init(
        number: Int = 0, score: MusicScore, bank: SoundBank, channelLayers: [Int], reverbDepth: Int
    ) throws {
        guard channelLayers.count == Self.channelCount else { throw FormatError("Invalid music layers.") }

        self.number = number
        self.score = score
        self.bank = bank
        self.channelLayers = channelLayers
        self.reverbDepth = reverbDepth
    }
}

extension MapMusic {
    /// - Parameters:
    ///   - song: A `BgmCmd`, one of ``SoundCatalog/songs``.
    ///   - ambience: The bank of the map's effects, which also sets the reverb.
    package init(song: Int, ambience: Int, catalog: SoundCatalog, library: Library) throws {
        guard let depth = try catalog.ambience(ambience).reverbDepth else {
            throw FormatError("Ambience \(ambience) sets no reverb.")
        }

        let files = try catalog.song(song)
        try self.init(
            number: song, score: MusicScore(library.file(atSector: files.score)),
            bank: SoundBank(library.file(atSector: files.bank)),
            channelLayers: files.channelLayers, reverbDepth: depth)
    }

    /// The reverb of MAP0_S00 without its song, for Combat Test.
    package static let silentCrashSite = MapMusic(silentWithReverb: crashSiteReverb)

    /// The reverb of a map that plays no song.
    package static func silence(at location: Location) -> MapMusic {
        location.isArena ? MapMusic(silentWithReverb: arenaReverb) : silentCrashSite
    }

    private init(silentWithReverb depth: Int) {
        number = 0
        score = MusicScore(tracks: [])
        bank = SoundBank(volume: 0, pan: 0, programs: [], samples: [])
        channelLayers = [Int](repeating: 0, count: Self.channelCount)
        reverbDepth = depth
    }
}
