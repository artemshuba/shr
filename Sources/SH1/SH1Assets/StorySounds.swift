import Foundation

/// The sound effects that the story of a map plays on the sound chip.
package struct StorySounds: Sendable {
    /// SFX IDs of `g_Vab_InfoTable`.
    package enum Cue: Int, Sendable {
        // BASE.VAB, which every map has.
        /// Another answer of a question.
        case choice = 1305
        case declines = 1306, accepts = 1307
        /// The door of the café.
        case doorOpens = 1309, doorCloses = 1310
        /// The two loops of the radio, which stay the same on every map.
        case radioInterference = 1321, radioStatic = 1322

        // MAP000.VAB.
        /// Cheryl's step.
        case footstep = 1353
        /// The gate to the alley and every other door that opens.
        case alley = 1354
        case lockedDoor = 1355
        case lighter = 1356
        /// The turning wheel of the wheelchair.
        case wheel = 1358
        /// The siren.
        case darkness = 1359
        case rain = 1360
        case ambience = 1361

        // MAP001.VAB.
        /// Cybil leaves the café.
        case cafeDoor = 1357
        /// Cybil bars Harry's way.
        case slam = 1368
        /// The pistol leaves its holster and disappears in Harry's jacket.
        case pistol = 1369
        /// Cybil sits down.
        case seat = 1370
        /// The Air Screamer taps on the first window.
        case crack = 1373
        /// The other window bursts.
        case glass = 1374, shards = 1375
        /// Harry gets up.
        case rise = 1385
        /// Harry takes the pistol.
        case grip = 1386

        // MAP105.VAB.
        /// The fire in the pit of the boiler room.
        case pit = 1478

        /// What a map without a story still plays.
        static let doors: [Self] = [.doorOpens, .doorCloses]
        static let boilerRoom: [Self] = [.pit]
        package static let crashSite: [Self] = [
            .footstep, .alley, .lockedDoor, .lighter, .wheel, .darkness, .rain, .ambience,
        ]
        package static let cafe: [Self] = [
            .choice, .declines, .accepts, .doorOpens, .doorCloses, .cafeDoor, .slam, .pistol, .seat,
            .radioInterference, .radioStatic, .crack, .glass, .shards, .rise, .grip,
        ]

        /// EUR `g_Vab_InfoTable.volumeMin`, where a caller has no need to give its own.
        package var trim: Int {
            switch self {
            case .choice, .declines: -10
            case .doorCloses: -20
            case .radioInterference: -100
            case .radioStatic: -80
            default: 0
            }
        }

        /// What Sd_SfxPlay adds to the note, in 1/128 of a semitone.
        package var fine: Int { self == .radioStatic ? 120 : 0 }

        var isCommon: Bool { rawValue <= Self.radioStatic.rawValue }

        var program: Int {
            switch self {
            case .radioInterference, .radioStatic: 1
            default: 0
            }
        }

        var note: Int {
            switch self {
            case .choice: 49
            case .declines: 50
            case .accepts: 51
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
            case .crack: 56
            case .glass: 59
            case .shards: 62
            case .rise: 57
            case .grip: 63
            case .pit: 43
            }
        }
    }

    /// Harry's footsteps by the floor under him, from BASE.VAB.
    package let steps: [CombatCue: SoundEffect]
    private let effects: [Cue: SoundEffect]

    /// - Parameter map: The map's own bank. Nil if none of the cues needs it.
    init(map: Data?, base: Data, cues: [Cue]) throws {
        let mapBank = try map.map { try SoundBank($0) }, baseBank = try SoundBank(base)
        effects = try Dictionary(
            uniqueKeysWithValues: cues.map { cue in
                guard let bank = cue.isCommon ? baseBank : mapBank else { throw FormatError("Missing sound bank.") }

                return (cue, try bank.effect(program: cue.program, note: cue.note))
            })
        steps = try Dictionary(
            uniqueKeysWithValues: CombatCue.footsteps.map {
                ($0, try baseBank.effect(program: $0.program, note: $0.note))
            })
    }

    package subscript(cue: Cue) -> SoundEffect? { effects[cue] }
}
