import SH1Assets

/// What a finished game leaves to the next one: Ranking_PrepareSavegame.
enum NextGame {
    /// EventFlag_M2S00_UnlockedKatanaRoom, EventFlag_M0S02_UnlockedChannelingStone and
    /// EventFlag_M0S02_UnlockedGasolineTank.
    private static let katanaFlag = 57, channelingStoneFlag = 58, gasolineFlag = 62
    /// EventFlag_M2S00_UsedGasolineOnChainsaw and EventFlag_M2S00_UsedGasolineOnRockDrill. The tools stay ready.
    private static let keptFlags: Set<Int> = [61, 183]

    /// - Parameters:
    ///   - endings: `extraOptionsEnabled`
    ///   - hasBlaster: Whether the Hyper Blaster comes along.
    static func prizes(for endings: Int, hasBlaster: Bool) -> Set<StoryItem> {
        var prizes: Set<StoryItem> = [.gasoline, .chainsaw, .drill]
        if opensKatanaRoom(endings) { prizes.insert(.katana) }
        if hasChannelingStone(endings) { prizes.insert(.channelingStone) }
        if hasBlaster { prizes.insert(.hyperBlaster) }
        return prizes
    }

    /// The save that the next game begins with. Harry wakes up in the café without anything.
    static func save(after playthrough: Playthrough, flags: Set<Int>, endings: Int, beam: BlasterColor) -> SaveRecord {
        var kept = flags.intersection(keptFlags)
        kept.insert(gasolineFlag)
        if opensKatanaRoom(endings) { kept.insert(katanaFlag) }
        if hasChannelingStone(endings) { kept.insert(channelingStoneFlag) }

        var story = StorySave(
            flags: kept, position: .zero, yaw: 0, belongings: Belongings(), condition: StoryCondition())
        story.playthrough = playthrough.next(beam: beam)
        return SaveRecord(story, in: Location.cafe.name, at: SaveRecord.nextFear)
    }

    /// One of the good endings and one of the bad ones.
    private static func opensKatanaRoom(_ endings: Int) -> Bool {
        endings & bits(.goodPlus, .good) != 0 && endings & bits(.badPlus, .bad) != 0
    }

    private static func hasChannelingStone(_ endings: Int) -> Bool { endings & bits(.goodPlus) != 0 }

    private static func bits(_ endings: GameResult.Ending...) -> Int { endings.reduce(0) { $0 | $1.rawValue } }
}
