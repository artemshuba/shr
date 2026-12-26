import Foundation

/// The end of the fight with the Incubator, func_800E3D18 of MAP7_S03. Two movies follow the scene.
package struct IncubatorFinale: Sendable {
    /// Offsets in MAP7_S03.BIN, with the names of the decompilation.
    private enum Offset {
        /// `D_800ED898`
        static let voices = 0x241e8
    }

    /// Messages 82 to 90 of the American version.
    private static let messages = 83...91
    package static let firstMessage = messages.lowerBound
    /// `Sfx_XaAudio602`, the voice that is on from the start.
    private static let firstVoice = 4698

    /// Harry stands in front of the boss, his state 51.
    package static let waiting = 812...815
    /// Harry calls for Cheryl, his state 162.
    package static let mourning = 837...936

    /// The last one of the scene.
    package static let lastPicture = 301

    package let track: SceneTrack
    package let heroKeys: HeroKeys
    package let speech: [StoryMessage]
    /// What the staff roll follows in the original. The first movie is the one of the map.
    package let lastMovie: StoryMedia

    init(_ library: Library, overlay: Data, texts: MapMessages) throws {
        track = try SceneTrack(library.file("ANIM/LAST5.DMS"))
        heroKeys = try HeroKeys(
            bank: library.file("ANIM/HB_M7S03.ANM"), story: [Self.waiting, Self.mourning] + IncubusFinale.heroKeys)
        speech = try StoryMessage.timed(Self.messages, in: texts)
        lastMovie = try LastMovie.ending.load(library, overlay: overlay)
    }

    /// The first movie, everything that is said in the scene before it, and the voices of ``IncubusFinale``.
    static func media(_ library: Library, overlay: Data) throws -> StoryMedia {
        try overlay.check(Offset.voices, (messages.count + 1) * 2)
        let voices = (0..<messages.count).map { overlay.u16(Offset.voices + $0 * 2) }
        guard overlay.u16(Offset.voices + messages.count * 2) == 0 else {
            throw FormatError("Unexpected voices of the scene in MAP7_S03.")
        }

        return try LastMovie.farewell.load(
            library, overlay: overlay, voices: [firstVoice] + voices + IncubusFinale.voices)
    }

    /// The voice of a page in ``MapScene/media``. The one that is on from the start comes first.
    package static func voice(of message: Int) -> Int { message - firstMessage + 1 }

    /// The first voice of ``IncubusFinale``.
    static var voiceCount: Int { messages.count + 1 }
}
