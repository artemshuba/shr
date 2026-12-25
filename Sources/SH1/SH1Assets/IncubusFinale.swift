import Foundation

/// The end of the fight with the Incubus: func_800E62CC and func_800E86BC of MAP7_S03 with their tracks, the bodies that
/// only they show, and the baby. A movie follows each of the scenes.
/// A class, for the same reason as ``CafeTrack``.
package final class IncubusFinale: Sendable {
    /// Harry's animations in ANIM/HB_M7S03.ANM, by the states of the original.
    package enum HarryKeys {
        /// 174, he looks at the woman in the light.
        package static let looks = 1071...1086
        /// 176, he runs with the baby. The same steps over and over.
        package static let runs = 1087...1110
        /// 179, he takes the baby.
        package static let takes = 1198...1249
        /// 180, he holds it.
        package static let holds = 1250...1265
        /// 181, he runs away.
        package static let leaves = 1266...1357
        /// 182, he looks at the Incubus.
        package static let faces = 1358...1374
        /// 183, he steps back.
        package static let recoils = 1375...1452
        /// The key of ``takes`` from which the baby is in his arms.
        package static let hasBaby = 1221
    }

    /// `BLOODY_INCUBATOR_ANIM_INFOS`, by the states of the original.
    package enum WomanKeys {
        /// 2, 3 and 4
        package static let bears = 0...54, gives = 55...117, falls = 118...152
        /// 6 and 7
        package static let appears = 153...213, kneels = 214...229
        /// 8 and 9
        package static let points = 230...260, waits = 261...276
        /// 11
        package static let lies = 295...295
    }

    /// `KAUFMANN_ANIM_INFOS`, state 21.
    package static let kaufmannKeys = 0...62

    /// What ``IncubatorFinale/heroKeys`` has for these scenes.
    static let heroKeys = [
        HarryKeys.looks, HarryKeys.runs, HarryKeys.takes, HarryKeys.holds, HarryKeys.leaves, HarryKeys.faces,
        HarryKeys.recoils,
    ]
    /// `Sfx_XaAudio596` as the Incubus dies, and `Sfx_XaAudio724`, the song of the good ending.
    static let voices = [4692, 4820]
    /// Their places in ``MapScene/media``.
    package static let death = IncubatorFinale.voiceCount, song = death + 1

    /// HarryBone_RightHand
    private static let hand = 10
    /// The names of the animations, which the scenes load instead of the usual ones.
    private static let womanMotion = "ANIM/BAR_LAST.ANM", kaufmannMotion = "ANIM/KAU_LAST.ANM"

    /// LAST4.DMS, the end of the Incubus.
    package let deathTrack: SceneTrack
    /// ENDBA.DMS, Harry on the run, and ENDBB.DMS, the woman whom he leaves behind.
    package let escapeTrack, womanTrack: SceneTrack
    /// The bloody Incubator, `Chara_BloodyIncubator`.
    package let woman: CharacterModel
    /// `Chara_EndingKaufmann`
    package let kaufmann: CharacterModel
    /// The baby in Harry's hand, `InvItemId_CutsceneBaby`.
    package let baby: CharacterModel
    /// The light of the escape, WORLD_ENV_PRESETS[9] and [17].
    package let ruinLight, hazeLight: LightPreset
    private let movies: [LastMovie: StoryMedia]

    init(_ library: Library, overlay: Data) throws {
        deathTrack = try SceneTrack(library.file("ANIM/LAST4.DMS"))
        escapeTrack = try SceneTrack(library.file("ANIM/ENDBA.DMS"))
        womanTrack = try SceneTrack(library.file("ANIM/ENDBB.DMS"))
        woman = try library.model("BAR", motion: Self.womanMotion)
        kaufmann = try library.model("KAU", motion: Self.kaufmannMotion)
        baby = try CharacterModel(
            name: "BABY", geometry: library.file("ITEM/BABY.PLM"), texture: library.file("ITEM/BABY.TIM"),
            motion: library.file("ANIM/HB_BASE.ANM"), texturePath: "ITEM/BABY.TIM", motionPath: "ANIM/HB_BASE.ANM",
            attachment: Self.hand)
        guard woman.frameCount > WomanKeys.lies.upperBound, kaufmann.frameCount > Self.kaufmannKeys.upperBound else {
            throw FormatError("Missing keys of the scene after the fight with the Incubus.")
        }

        ruinLight = try LightPreset(9, in: library.program)
        hazeLight = try LightPreset(17, in: library.program)
        movies = try Dictionary(
            uniqueKeysWithValues: [LastMovie.ruin, .escape].map { ($0, try $0.load(library, overlay: overlay)) })
    }

    package func movie(_ movie: LastMovie) -> StoryMedia? { movies[movie] }
}
