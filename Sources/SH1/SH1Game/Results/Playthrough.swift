import SH1Assets

/// What `s_Savegame` keeps of a whole game besides its story. The screen after the credits judges it, and the next game
/// takes a part of it along.
package struct Playthrough: Codable, Equatable, Sendable {
    private static let mostContinues = 99, mostClearedGames = 99
    /// `pickedUpSpecialItemCount` holds the color of the Hyper Blaster's beam above these bits.
    private static let beamShift = 3
    /// The things that Inventory_AddSpecialItem counts as special ones.
    private static let specialItems: Set<StoryItem> = [
        .drill, .chainsaw, .katana, .hyperBlaster, .gasoline, .channelingStone,
    ]
    /// The things that count only once, because Harry can put them back: `inventoryItemFlags`.
    private static let returnedItems: Set<StoryItem> = [
        .channelingStone, .plateOfTurtle, .plateOfHatter, .plateOfCat, .plateOfQueen, .lighter, .videoTape, .camera,
    ]

    /// `gameDifficulty`
    var difficulty = CombatDifficulty.normal
    var way = WalkedWay()
    var fights = FightCount()
    /// `pickedUpItemCount`
    var items = 0
    /// `pickedUpSpecialItemCount`, together with ``beam``.
    var specialItems = 0
    /// `continueCount`
    private(set) var continues = 0
    /// `clearGameCount`
    private(set) var clearedGames = 0
    /// `clearGameEndings`: the endings of the games before this one, by their bits in `e_GameEndingFlags`.
    private(set) var clearedEndings = 0
    /// `isNextFearMode`
    private(set) var isNextFear = false
    private var countedOnce = Set<Int>()

    /// What the results show of ``specialItems``. The original takes three bits.
    var countedSpecialItems: Int { specialItems & 7 }
    /// Game_HyperBlasterBeamColorGet
    var beam: BlasterColor { BlasterColor(rawValue: specialItems >> Self.beamShift) ?? .green }
    /// Inventory_HyperBlasterUnlockTest without the light gun of the console: the UFO ending brings the Hyper Blaster.
    var bringsBlaster: Bool { clearedGames != 0 && clearedEndings & GameResult.Ending.ufo.rawValue != 0 }

    init() {}

    /// Counts for the tests of the score.
    init(
        difficulty: CombatDifficulty = .normal, way: WalkedWay = WalkedWay(), fights: FightCount = FightCount(),
        items: Int = 0, specialItems: Int = 0, continues: Int = 0, clearedGames: Int = 0, clearedEndings: Int = 0
    ) {
        self.difficulty = difficulty
        self.way = way
        self.fights = fights
        self.items = items
        self.specialItems = specialItems
        self.continues = continues
        self.clearedGames = clearedGames
        self.clearedEndings = clearedEndings
    }

    /// Inventory_AddSpecialItem
    mutating func count(_ item: StoryItem) {
        if Self.returnedItems.contains(item), !countedOnce.insert(item.rawValue).inserted { return }

        if Self.specialItems.contains(item) { specialItems += 1 } else { items += 1 }
    }

    /// SysState_GameOver_Update
    mutating func goOn() { continues = min(Self.mostContinues, continues + 1) }

    /// func_800E9C28 of MAP7_S03, after the last movie.
    ///
    /// - Parameter ending: The bit of the ending in `e_GameEndingFlags`.
    mutating func finish(with ending: Int) {
        clearedGames = min(Self.mostClearedGames, clearedGames + 1)
        clearedEndings |= ending
        isNextFear = true
    }

    /// Ranking_PrepareSavegame: what the next game knows of this one.
    ///
    /// - Parameter beam: What the score has earned.
    func next(beam: BlasterColor) -> Self {
        var next = Self()
        next.difficulty = CombatDifficulty(rawValue: difficulty.rawValue + 1) ?? .hard
        next.clearedGames = clearedGames
        next.clearedEndings = clearedEndings
        next.isNextFear = true
        next.specialItems = beam.rawValue << Self.beamShift

        return next
    }
}
