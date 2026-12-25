/// A boss that has scenes. SHR runs its fight, and in the scenes the functions of its map move it like anybody else.
package enum StagedEnemy: Int, CaseIterable, Sendable {
    // By `e_CharaId`.
    case floatstinger = 15
    case twinfeeler = 20
    case incubus = 22
    case monsterCybil = 24
    /// The Incubator of the scenes. For the fight the map gives the same character the update of the monster.
    case monsterIncubator = 36

    /// EventFlag_324 and 326: the larva has shown itself, and it has crept away to die.
    private static let feelerFlags = (begins: 324, ends: 326)
    /// EventFlag_349 and 350: the moth has shown itself, and it has no health left.
    private static let mothFlags = (begins: 349, ends: 350)
    /// EventFlag_467, 444, 445 and 446: Cybil fights, has no use for her pistol, has thrown it away, and has lost.
    private static let cybilFlags = (begins: 467, halfway: 444, goesOn: 445, ends: 446)
    /// EventFlag_448: Harry has used the Aglaophotis on Cybil.
    private static let treatedFlag = 448

    /// EventFlag_577 and 582: the scene before the fight is over, and the Incubator has no health left.
    private static let incubatorFlags = (begins: 577, ends: 582)
    /// EventFlag_577 and 578: the same for the Incubus.
    private static let incubusFlags = (begins: 577, ends: 578)
    /// EventFlag_M5S03_KaufmannHasMotorcycleVial: the Incubus fights in the place of the Incubator.
    private static let vialFlag = 391

    /// EventFlag_335: Harry has come back to the larva, and a short scene begins the fight again.
    private static let feelerReturnFlag = 335
    /// `FloatstingerControl_6`, `MonsterCybilControl_1` and `MonsterCybilControl_3`.
    private static let mothFallsState = 6, cybilHandsState = 1, cybilWaitsState = 3

    /// The place among the characters of the map that its functions ask for. Nil if any will do.
    var slot: Int? {
        switch self {
        case .incubus: 2
        case .monsterIncubator: 4
        case .floatstinger, .twinfeeler, .monsterCybil: nil
        }
    }

    /// `stateStep`, with which it is in the state between the fight and the scene that follows.
    ///
    /// - Parameter isBeaten: Whether it has no health left.
    package func start(isBeaten: Bool) -> Int {
        switch self {
        case .floatstinger: isBeaten ? 4 : 3
        case .monsterCybil: 3
        case .twinfeeler: 1
        // `IncubusControl_13`: it hovers until the scene goes on with it.
        case .incubus: 13
        // It stays where it is: func_800DFB50.
        case .monsterIncubator: 4
        }
    }

    /// The state that the fight leaves it in. Nil for the one of ``start(isBeaten:)``.
    func state(isBeaten: Bool) -> Int? {
        switch self {
        case .floatstinger: isBeaten ? Self.mothFallsState : nil
        case .monsterCybil: isBeaten ? Self.cybilHandsState : Self.cybilWaitsState
        case .twinfeeler, .incubus, .monsterIncubator: nil
        }
    }

    /// Whether the story is between the scenes before and after the fight.
    package func fights(_ flags: Set<Int>) -> Bool {
        switch self {
        case .floatstinger: flags.contains(Self.mothFlags.begins) && !flags.contains(Self.mothFlags.ends)
        case .twinfeeler:
            flags.contains(Self.feelerFlags.begins) && !flags.contains(Self.feelerFlags.ends)
                && !flags.contains(Self.feelerReturnFlag)
        case .monsterCybil:
            flags.contains(Self.cybilFlags.begins) && !flags.contains(Self.cybilFlags.ends)
                && (!flags.contains(Self.cybilFlags.halfway) || flags.contains(Self.cybilFlags.goesOn))
                && !isSaved(flags)
        case .incubus:
            flags.contains(Self.incubusFlags.begins) && !flags.contains(Self.incubusFlags.ends)
        case .monsterIncubator:
            flags.contains(Self.incubatorFlags.begins) && !flags.contains(Self.incubatorFlags.ends)
                && !flags.contains(Self.vialFlag)
        }
    }

    /// Whether Harry has ended the fight without a loser. The scene that follows waits for the item itself.
    package func isSaved(_ flags: Set<Int>) -> Bool { self == .monsterCybil && flags.contains(Self.treatedFlag) }

    /// The flag that ends the fight, or its first half.
    ///
    /// - Parameter isHalfway: Whether Cybil has only lost her pistol.
    package func endFlag(isHalfway: Bool) -> Int {
        switch self {
        case .floatstinger: Self.mothFlags.ends
        case .twinfeeler: Self.feelerFlags.ends
        case .monsterCybil: isHalfway ? Self.cybilFlags.halfway : Self.cybilFlags.ends
        case .incubus: Self.incubusFlags.ends
        case .monsterIncubator: Self.incubatorFlags.ends
        }
    }
}
