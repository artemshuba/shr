import Foundation

/// The other end of the fight on the merry-go-round, `func_800E3244` of MAP6_S04. Harry pours the Aglaophotis over
/// Cybil, and the parasite leaves her.
package struct CarouselRescue: Sendable {
    /// Addresses in MAP6_S04.BIN.
    private enum Offset {
        /// D_800EBA34, the commands of the voices.
        static let voices = 0x223c4
        /// PARASITE_ANIM_INFOS
        static let parasite = 0x2184c
    }

    private static let voiceCount = 23

    /// The message without a text that only has a voice: Cybil cries out as the liquid burns her.
    package static let cry = 40
    /// All that the two of them say.
    package static let lines = 18...39

    /// Harry's clips by the states that the scene gives him.
    package enum HeroFrames {
        /// 151, he stamps on the parasite.
        package static let stamps = 1106...1125
        /// 160, he steps back.
        package static let retreats = 1126...1206
        /// 161, he runs to Cybil and kneels down.
        package static let kneels = 1207...1236
        /// 163, he comes closer.
        package static let approaches = 1337...1346
        /// 185, he empties the bottle over her.
        package static let pours = 1377...1410
        /// 170, he takes out the bottle.
        package static let draws = 1411...1436
        /// 189, he holds her.
        package static let holds = 1437...1452

        /// In ascending order.
        static let all = [stamps, retreats, kneels, approaches, pours, draws, holds]
        fileprivate static let slow = holds
    }

    package let track: SceneTrack
    package let parasite: CharacterModel
    package let parasiteTracks: EnemyTracks<ParasiteMotion>
    /// CutscenePlasticBottle, on the joint of Harry's right hand.
    package let bottle: CharacterModel
    /// ``lines``, one message each.
    package let messages: [StoryMessage]

    init(_ library: Library, overlay: Data, texts: MapMessages) throws {
        track = try SceneTrack(library.file("ANIM/AMUSE1.DMS"))
        parasite = try library.model("ICU")
        parasiteTracks = try EnemyTracks(overlay, at: Offset.parasite, frames: parasite.frameCount)
        bottle = try library.heldItem("BOTL")
        messages = try StoryMessage.timed(Self.lines, in: texts)
        let cry = try StoryMessage.timed(Self.cry...Self.cry, in: texts)
        guard cry.allSatisfy({ $0.text.isEmpty && $0.endsGroup }), messages.last?.endsGroup == true else {
            throw FormatError("Unexpected messages of the rescue in MAP6_S04.")
        }

        try MonsterCybilAssets.validateHarry(
            overlay,
            clips: HeroFrames.all.map { keys in
                let isSlow = keys == HeroFrames.slow
                return (keys, isSlow ? 5 : 10, isSlow ? 5 : 10, isSlow)
            })
    }

    /// The commands of the voices, by ``voice(of:)``.
    static func voiceCommands(_ overlay: Data) throws -> [Int] {
        try overlay.check(Offset.voices, voiceCount * 2)
        return (0..<voiceCount).map { overlay.u16(Offset.voices + $0 * 2) }
    }

    /// The place of the voice of a message in ``StoryMedia/voices``. The cry comes first.
    package static func voice(of message: Int) -> Int { message == cry ? 0 : message - lines.lowerBound + 1 }
}

extension Library {
    /// Something that Harry's right hand holds without fighting with it.
    fileprivate func heldItem(_ name: String) throws -> CharacterModel {
        let texture = "ITEM/\(name).TIM", motion = "ANIM/HB_BASE.ANM"
        return try CharacterModel(
            name: name, geometry: file("ITEM/\(name).PLM"), texture: file(texture), motion: file(motion),
            texturePath: texture, motionPath: motion, attachment: 10)
    }
}
