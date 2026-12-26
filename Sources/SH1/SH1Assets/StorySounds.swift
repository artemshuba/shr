import Foundation

/// The sound effects that the story of a map plays on the sound chip.
package struct StorySounds: Sendable {
    /// An SFX ID of `g_Vab_InfoTable`. The named ones belong to the story that SHR has written out.
    package struct Cue: RawRepresentable, Hashable, Sendable {
        // FIRST.VAB, the bank of the main menu.
        /// Sfx_MenuStartGame
        package static let startsGame = Self(rawValue: 1281)

        // BASE.VAB, which every map has.
        package static let error = Self(rawValue: 1304)
        /// Another answer of a question.
        package static let choice = Self(rawValue: 1305)
        package static let declines = Self(rawValue: 1306)
        package static let accepts = Self(rawValue: 1307)
        /// The paper map opens.
        package static let paper = Self(rawValue: 1308)
        /// The door of the café.
        package static let doorOpens = Self(rawValue: 1309)
        package static let doorCloses = Self(rawValue: 1310)
        /// The two loops of the radio, which stay the same on every map.
        package static let radioInterference = Self(rawValue: 1321)
        package static let radioStatic = Self(rawValue: 1322)
        package static let medicine = Self(rawValue: 1325)

        // MAP000.VAB.
        /// Cheryl's step.
        package static let footstep = Self(rawValue: 1353)
        /// The gate to the alley and every other door that opens.
        package static let alley = Self(rawValue: 1354)
        package static let lockedDoor = Self(rawValue: 1355)
        package static let lighter = Self(rawValue: 1356)
        /// The turning wheel of the wheelchair.
        package static let wheel = Self(rawValue: 1358)
        /// The siren.
        package static let darkness = Self(rawValue: 1359)
        package static let rain = Self(rawValue: 1360)
        package static let ambience = Self(rawValue: 1361)

        // MAP001.VAB.
        /// Cybil leaves the café.
        package static let cafeDoor = Self(rawValue: 1357)
        /// Cybil bars Harry's way.
        package static let slam = Self(rawValue: 1368)
        /// The pistol leaves its holster and disappears in Harry's jacket.
        package static let pistol = Self(rawValue: 1369)
        /// Cybil sits down.
        package static let seat = Self(rawValue: 1370)
        /// The Air Screamer taps on the first window.
        package static let crack = Self(rawValue: 1373)
        /// The other window bursts.
        package static let glass = Self(rawValue: 1374)
        package static let shards = Self(rawValue: 1375)
        /// Harry gets up.
        package static let rise = Self(rawValue: 1385)
        /// Harry takes the pistol.
        package static let grip = Self(rawValue: 1386)

        // MAP105.VAB.
        /// The fire in the pit of the boiler room.
        package static let pit = Self(rawValue: 1478)

        // MAP405.VAB.
        /// Swells while the Floatstinger falls.
        package static let omen = Self(rawValue: 1522)

        // MAP604.VAB. Harry stamps on the parasite.
        package static let stamp = Self(rawValue: 1619)
        /// The voice of the parasite, which goes on until it is dead, and its first cry.
        package static let parasite = Self(rawValue: 1624), parasiteCry = Self(rawValue: 1625)
        /// The bottle of the Aglaophotis.
        package static let bottle = Self(rawValue: 1629)

        /// What a map without a story still plays.
        static let doors: [Self] = [.doorOpens, .doorCloses]
        /// What the menus play.
        static let menus: [Self] = [.error, .choice, .declines, .accepts, .paper, .medicine]
        static let boilerRoom: [Self] = [.pit]
        static let roof: [Self] = [.omen]
        package static let crashSite: [Self] =
            [
                .footstep, .alley, .lockedDoor, .lighter, .wheel, .darkness, .rain, .ambience,
            ] + menus
        package static let cafe: [Self] =
            [
                .doorOpens, .doorCloses, .cafeDoor, .slam, .pistol, .seat, .radioInterference, .radioStatic, .crack,
                .glass, .shards, .rise, .grip,
            ] + menus

        package let rawValue: Int

        /// EUR `g_Vab_InfoTable.volumeMin` of a named sound, where a caller has no need to give its own. See
        /// ``StorySounds/trim(of:)`` for the others.
        package var trim: Int {
            switch self {
            case .choice, .declines: -10
            case .doorCloses: -20
            case .radioInterference: -100
            case .radioStatic: -80
            case .omen: -110
            case .medicine: -60
            default: 0
            }
        }

        /// What Sd_SfxPlay adds to the note, in 1/128 of a semitone.
        package var fine: Int { self == .radioStatic ? 120 : 0 }

        package init(rawValue: Int) { self.rawValue = rawValue }

        var isCommon: Bool { rawValue <= Self.medicine.rawValue }

        /// The program of a named sound in its bank.
        var program: Int {
            switch self {
            case .radioInterference, .radioStatic, .medicine: 1
            default: 0
            }
        }

        /// The note of a named sound. Zero, which no sound has, for the others.
        var note: Int {
            switch self {
            case .error: 48
            case .choice: 49
            case .declines: 50
            case .accepts: 51
            case .paper: 52
            case .doorOpens: 53
            case .doorCloses: 54
            case .footstep: 5
            case .alley: 51
            case .lockedDoor: 52
            case .lighter: 53
            case .wheel: 57
            case .darkness: 58
            case .rain: 60
            case .ambience: 61
            case .cafeDoor: 54
            case .slam: 48
            case .pistol: 49
            case .seat: 50
            case .radioInterference: 51
            case .radioStatic: 52
            case .medicine: 56
            case .crack: 56
            case .glass: 59
            case .shards: 62
            case .rise: 57
            case .grip: 63
            case .pit: 43
            case .omen: 68
            default: 0
            }
        }
    }

    /// Harry's footsteps by the floor under him, from BASE.VAB.
    package let steps: [CombatCue: SoundEffect]
    private let effects: [Cue: SoundEffect]
    /// Where the sounds come from that only their numbers name.
    private let banks: Banks?

    private struct Banks {
        let common, map: SoundBank
        let catalog: SoundCatalog
    }

    /// - Parameter map: The map's own bank. Nil if none of the cues needs it.
    init(map: Data?, base: Data, cues: [Cue]) throws {
        let mapBank = try map.map { try SoundBank($0) }, baseBank = try SoundBank(base)
        effects = try Dictionary(
            uniqueKeysWithValues: cues.map { cue in
                guard let bank = cue.isCommon ? baseBank : mapBank else { throw FormatError("Missing sound bank.") }

                return (cue, try bank.effect(program: cue.program, note: cue.note))
            })
        banks = nil
        steps = try Self.steps(in: baseBank)
    }

    /// All sounds that the tables and functions of a map can name by their numbers.
    ///
    /// - Parameter ambience: The number that brings the map's own bank.
    init(ambience: Int, catalog: SoundCatalog, library: Library) throws {
        let common = try SoundBank(library.file("1ST/BASE.VAB"))
        let map = try SoundBank(library.file(atSector: catalog.ambience(ambience).bank))
        effects = [:]
        banks = Banks(common: common, map: map, catalog: catalog)
        steps = try Self.steps(in: common)
    }

    /// Nil for a sound that the map does not have.
    package subscript(cue: Cue) -> SoundEffect? {
        if let effect = effects[cue] { return effect }
        guard let (bank, entry) = source(of: cue) else { return nil }

        return try? bank.effect(program: entry.program, note: entry.note)
    }

    private static func steps(in bank: SoundBank) throws -> [CombatCue: SoundEffect] {
        try Dictionary(
            uniqueKeysWithValues: CombatCue.footsteps.map {
                ($0, try bank.effect(program: $0.program, note: $0.note))
            })
    }

    /// Everything that sounds together for a cue, such as the two sides of a stereo sound.
    package func tones(of cue: Cue) -> [SoundEffect] {
        if let effect = effects[cue] { return [effect] }
        guard let (bank, entry) = source(of: cue) else { return [] }

        return (try? bank.effects(program: entry.program, note: entry.note)) ?? []
    }

    /// How much of its volume a sound loses.
    package func trim(of cue: Cue) -> Int { entry(of: cue)?.trim ?? cue.trim }

    /// Nil for a sound that comes from none of the two banks.
    private func source(of cue: Cue) -> (SoundBank, SoundCatalog.Effect)? {
        guard let banks, let entry = entry(of: cue), entry.bank != .weapon else { return nil }

        return (entry.bank == .common ? banks.common : banks.map, entry)
    }

    private func entry(of cue: Cue) -> SoundCatalog.Effect? { (try? banks?.catalog.effect(cue.rawValue)) ?? nil }
}
