import Foundation

/// The models, motions and tables of one kind of puppet. MAP3_S03, MAP3_S04, MAP3_S05 and MAP7_S01 hold the same
/// code and the same tables, so MAP3_S03 stands for all of them.
package struct PuppetAssets: Sendable {
    /// Offsets in MAP3_S03.BIN.
    private enum Offset {
        /// Update functions by character ID, 16 and 18.
        static let nurseUpdate = 0x1d8, doctorUpdate = 0x1e0
        static let traits = 0xc10c
        static let hurtSounds = 0xc1dc, sounds = 0xc1ec, keySounds = 0xc234
        /// Harry's animation pairs from status 76 and the table that selects them.
        static let harryPairs = 0x38, harryRows = 0x3c
    }

    /// Sounds for each voice.
    private static let voiceSize = 9
    private static let keyCount = 578

    package let species: PuppetSpecies
    package let tracks: EnemyTracks<PuppetMotion>
    /// The Doctor has one row, the Nurse three.
    package let traits: [PuppetTraits]
    /// In the order of the original's sound index. Volumes are Q8.
    package let voice: [(cue: CombatCue, volume: Int)]
    /// HB_M3S03, Harry's clips for MAP3_S03 from key 676.
    package let harryBank: Data
    private let models: [PuppetLook: CharacterModel]
    /// Entries of ``voice`` by animation key.
    private let steps: [Int?]

    init(_ library: Library, species: PuppetSpecies) throws {
        self.species = species
        models = try library.puppets(species)

        let overlay = try library.file("VIN/MAP3_S03.BIN")
        try Self.validate(overlay)
        let rows = (0..<4).map { PuppetTraits(overlay, at: Offset.traits + $0 * PuppetTraits.size) }
        traits = species == .doctor ? [rows[0]] : Array(rows[1...])
        tracks = try EnemyTracks(overlay, at: traits[0].tracks - MapEvent.overlayBase, frames: Self.keyCount)

        let first = Offset.sounds + traits[0].voice * Self.voiceSize * 4
        voice = try (0..<Self.voiceSize).map { index in
            let id = overlay.u16(first + index * 4)
            guard let cue = CombatCue(rawValue: id) else { throw FormatError("Unknown puppet sound \(id).") }
            return (cue, overlay.u16(first + index * 4 + 2))
        }
        // PuppetNurse_AnimSfxGet: a scrape and two feet.
        steps = (0..<Self.keyCount).map { [nil, 6, 7, 8][overlay.u8(Offset.keySounds + $0)] }

        try Self.validateHold(overlay)
        harryBank = try library.file("ANIM/HB_M3S03.ANM")
        try harryBank.check(0, (927 - OpeningTrack.firstMapFrame) * HeroAnimation.keySize)
    }

    package func model(_ look: PuppetLook) -> CharacterModel {
        guard let model = models[look] else { preconditionFailure("The decoder builds every look.") }

        return model
    }

    /// The sound that belongs to an animation key.
    package func step(at key: Int) -> Int? { steps[key] }

    static func validate(_ map: Data) throws {
        try map.check(0, Offset.keySounds + keyCount)
        let rows = (0..<4).map { PuppetTraits(map, at: Offset.traits + $0 * PuppetTraits.size) }
        let hurt = (0..<4).map { map.u32(Offset.hurtSounds + $0 * 4) }
        guard map.u32(Offset.nurseUpdate) == 0x800cfa70, map.u32(Offset.doctorUpdate) == 0x800cfacc,
            rows.map(\.slash) == [58, 57, 57, 57], rows.map(\.voice) == [1, 0, 0, 0],
            rows.map(\.tracks) == [0x800d719c, 0x800d6ebc, 0x800d6ebc, 0x800d6ebc], hurt == [3, 3, 4, 5],
            (0..<keyCount).allSatisfy({ map.u8(Offset.keySounds + $0) < 4 })
        else {
            throw FormatError("Unexpected MAP3_S03 puppet tables.")
        }
    }

    /// Harry's rows for player states 10, 13, 16 and 20, the hold from the front and from behind.
    static func validateHold(_ map: Data) throws {
        let pairs = map.u32(Offset.harryPairs) - MapEvent.overlayBase
        let rows = map.u32(Offset.harryRows) - MapEvent.overlayBase
        let count = 40
        try map.check(rows, count * 8)

        for (keys, link, rate, loops) in [
            (790...824, 8, 18, true), (825...858, 8, 18, true), (859...892, 30, 24, false), (893...926, 30, 24, false),
        ] {
            let found = (0..<count).contains { row in
                let item = rows + row * 8, status = 76 + 2 * row, pair = pairs + row * 32
                let successor = loops ? 0xff : status + 1
                return map.u8(item) == status && map.u16(item + 4) == keys.lowerBound
                    && map.u16(item + 6) == keys.upperBound && map.u32(pair + 8) == link * 4096
                    && map.u16(pair + 14) == keys.lowerBound
                    && map.u32(pair + 16) == (loops ? 0x8004457c : 0x80044434)
                    && map.u32(pair + 20) == status + 1 + successor << 16 && map.u32(pair + 24) == rate * 4096
                    && map.u16(pair + 28) == keys.lowerBound && map.u16(pair + 30) == keys.upperBound
            }
            guard found else { throw FormatError("Unexpected torso hold animation \(keys).") }
        }
    }
}
