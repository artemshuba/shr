import Foundation

/// The sound effects that the story of MAP0_S00 plays on the sound chip.
package struct StorySounds: Sendable {
    /// Sounds 1353...1356 and 1358...1361 of `g_Vab_InfoTable`, all in program 0 of MAP000.VAB.
    package enum Cue: CaseIterable, Sendable {
        /// Cheryl's step.
        case footstep
        /// The gate to the alley and every other door that opens.
        case alley
        case lockedDoor
        case lighter
        /// The turning wheel of the wheelchair.
        case wheel
        /// The siren.
        case darkness
        case rain
        case ambience

        var note: Int {
            switch self {
            case .footstep: 5
            case .alley: 51
            case .lockedDoor: 52
            case .lighter: 53
            case .wheel: 57
            case .darkness: 58
            case .rain: 60
            case .ambience: 61
            }
        }
    }

    private static let program = 0

    /// Harry's footsteps by the floor under him, from BASE.VAB.
    package let steps: [CombatCue: SoundEffect]
    private let effects: [Cue: SoundEffect]

    init(map: Data, base: Data) throws {
        let mapBank = try SoundBank(map), baseBank = try SoundBank(base)
        effects = try Dictionary(
            uniqueKeysWithValues: Cue.allCases.map {
                ($0, try mapBank.effect(program: Self.program, note: $0.note))
            })
        steps = try Dictionary(
            uniqueKeysWithValues: CombatCue.footsteps.map {
                ($0, try baseBank.effect(program: $0.program, note: $0.tone.note))
            })
    }

    package subscript(cue: Cue) -> SoundEffect? { effects[cue] }
}
