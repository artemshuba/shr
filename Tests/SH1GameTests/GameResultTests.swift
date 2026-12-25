import Foundation
import SH1Assets
import Testing
@testable import SH1Game

private let hour = 3600.0

private func judge(
    _ playthrough: Playthrough, ending: GameResult.Ending = .bad, saves: Int = 0, seconds: Double = hour,
    seenEndings: Int? = nil, hasBlaster: Bool = false
) -> GameResult {
    var finished = playthrough
    finished.finish(with: ending.rawValue)
    return GameResult(
        finished, ending: ending.rawValue, saves: saves, seconds: seconds,
        seenEndings: seenEndings ?? ending.rawValue, hasBlaster: hasBlaster)
}

/// Ranking_EvaluateScore, reckoned by hand.
struct GameResultTests {
    @Test func bestGameHasAHundredPoints() {
        let fights = FightCount(shots: 100, long: 100, shootingKills: 200, fightingKills: 50)
        let result = judge(
            Playthrough(fights: fights, items: 150, specialItems: 5, continues: 1, clearedGames: 4),
            ending: .goodPlus, saves: 2, seconds: 90 * 60 - 1)
        #expect(result.score == 100 && result.beam == .green)
        #expect(
            result.gold == [
                .ending, .items, .saves, .continues, .time, .clearedGames, .specialItems, .shooting, .kills,
            ])
    }

    @Test func usualGameLosesPointsEverywhere() {
        let fights = FightCount(
            shots: 100, close: 20, middle: 30, long: 20, dark: 10, shootingKills: 40, fightingKills: 30)
        func result(_ difficulty: CombatDifficulty) -> GameResult {
            judge(
                Playthrough(difficulty: difficulty, fights: fights, items: 60, continues: 3), saves: 8,
                seconds: 200 * 60 + 59)
        }

        // 1 for the ending, 4 for the things, 3 for the saves, 4 for the deaths, 3 for the time, 2 for the first game,
        // 8 for the shots, and 4 and 6 for the kills.
        #expect(result(.normal).score == 35 && result(.hard).score == 35 && result(.easy).score == 30)
        #expect(result(.normal).gold == [] && result(.normal).beam == .red)
        let style = result(.normal).style
        #expect([style?.short, style?.middle, style?.long, style?.blind] == [20, 40, 20, 20])
    }

    @Test func scoreWithoutAShot() {
        let result = judge(Playthrough(continues: 20), ending: .ufo, saves: 40, seconds: 13 * hour)
        // 2 for the first game, 10 for the shots, and half of 20 for the kills.
        #expect(result.score == 22 && result.style == nil && result.gold == [.shooting])
    }

    /// Fifteen attacks with the special weapons are free, and five more with every finished game.
    @Test(arguments: [(20, 30), (25, 15), (70, 1)]) func specialWeaponsMakeKillsCheap(attacks: Int, points: Int) {
        let fights = FightCount(shots: 100, special: attacks, shootingKills: 200, fightingKills: 50)
        let result = judge(Playthrough(fights: fights), ending: .ufo, saves: 40, seconds: 13 * hour)
        // 5 for no deaths and 2 for the first game. The shots miss, and give nothing.
        #expect(result.score == 7 + points)
    }

    @Test func endingsOpenTheThingsOfTheNextGame() {
        typealias Ending = GameResult.Ending
        let tools: Set<StoryItem> = [.gasoline, .chainsaw, .drill]
        #expect(judge(Playthrough()).prizes == tools)
        #expect(judge(Playthrough(), ending: .goodPlus).prizes == tools.union([.channelingStone]))
        let both = Ending.good.rawValue | Ending.bad.rawValue
        #expect(judge(Playthrough(), seenEndings: both).prizes == tools.union([.katana]))
        #expect(judge(Playthrough(), ending: .ufo).prizes == tools.union([.hyperBlaster]))
        #expect(judge(Playthrough(), hasBlaster: true).prizes == tools.union([.hyperBlaster]))
    }
}

/// Ranking_PrepareSavegame
struct NextGameTests {
    @Test(arguments: [(CombatDifficulty.easy, CombatDifficulty.normal), (.normal, .hard), (.hard, .hard)])
    func nextGameIsHarder(difficulty: CombatDifficulty, next: CombatDifficulty) {
        #expect(Playthrough(difficulty: difficulty).next(beam: .red).difficulty == next)
    }

    @Test func nextGameKeepsLittle() throws {
        var playthrough = Playthrough(
            fights: FightCount(shots: 9), items: 80, specialItems: 3, continues: 4, clearedGames: 1, clearedEndings: 2)
        playthrough.finish(with: GameResult.Ending.badPlus.rawValue)
        let record = NextGame.save(after: playthrough, flags: [2, 61, 186], endings: 0b110, beam: .yellow)
        let data = try JSONEncoder().encode(record), read = try JSONDecoder().decode(SaveRecord.self, from: data)
        #expect(read == record && read.location == .cafe && read.isNextGame && read.isNextFear)
        #expect(read.count == 0 && read.seconds == 0 && read.items.isEmpty && read.paperMaps == [])
        #expect(read.flags == [57, 61, 62])

        let next = read.story.playthrough
        #expect(next.clearedGames == 2 && next.clearedEndings == 0b110 && next.isNextFear && !next.bringsBlaster)
        #expect(next.beam == .yellow && next.countedSpecialItems == 0)
        #expect(next.items == 0 && next.continues == 0 && next.fights == FightCount())
    }

    @Test func ufosBringTheHyperBlaster() {
        var playthrough = Playthrough()
        #expect(!playthrough.bringsBlaster)
        playthrough.finish(with: GameResult.Ending.ufo.rawValue)
        #expect(playthrough.next(beam: .red).bringsBlaster)
    }

    @Test func oldSavesStillLoad() throws {
        let story = StorySave(
            flags: [], position: .zero, yaw: 0, belongings: Belongings(), condition: StoryCondition())
        let data = try JSONEncoder().encode(SaveRecord(story, in: Location.cafe.name, at: 1))
        var fields = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        fields["playthrough"] = nil
        let old = try JSONSerialization.data(withJSONObject: fields)
        let read = try JSONDecoder().decode(SaveRecord.self, from: old)
        #expect(read.story.playthrough == Playthrough() && !read.isNextFear)
    }
}

struct PlaythroughTests {
    /// Inventory_AddSpecialItem
    @Test func thingsCountByTheirKind() {
        var playthrough = Playthrough()
        for item in [StoryItem.healthDrink, .healthDrink, .camera, .camera, .katana, .channelingStone] {
            playthrough.count(item)
        }
        #expect(playthrough.items == 3 && playthrough.specialItems == 2)
    }

    /// func_8009151C
    @Test func attacksCountByTheirKind() {
        var fights = FightCount()
        for attack in [FightCount.Attack.closeShot, .darkShot, .blindShot, .blaster, .specialBlade] {
            fights.add(attack)
        }
        #expect(fights.shots == 4 && fights.closeShots == 1 && fights.darkShots == 1 && fights.specialAttacks == 2)

        var most = FightCount(shots: 49_999, fightingKills: 3_999)
        most.add(FightCount(shots: 5, fightingKills: 5))
        #expect(most == FightCount(shots: 50_000, fightingKills: 4_000))
    }

    @Test func onlyAWalkIsAWalk() {
        var way = WalkedWay()
        way.add(2, as: .walk)
        way.add(3, as: .run)
        way.add(4, as: .idle)
        #expect(way == WalkedWay(walked: 2, ran: 3))
    }
}

/// The last steps of GameState_ItemScreens_Update.
struct ResultsScreenTests {
    private static func screen() -> ResultsScreen {
        ResultsScreen(
            judge(Playthrough()), nextGame: NextGame.save(after: Playthrough(), flags: [], endings: 0, beam: .red))
    }

    private static func press(
        _ screen: inout ResultsScreen, _ button: MenuButton, on black: BlackScreen = .clear
    ) -> [MenuEffect] {
        var pad = MenuPad()
        pad.update([button])
        screen.tick(pad, screen: black)
        return screen.effects
    }

    @Test func questionFollowsTheResults() {
        var screen = Self.screen()
        #expect(Self.press(&screen, .left) == [.fade(.reveals)] && screen.saves == nil)
        #expect(Self.press(&screen, .left) == [] && screen.saves == nil)
        #expect(Self.press(&screen, .enter) == [] && screen.saves == true)
        #expect(Self.press(&screen, .left) == [.sound(.choice, balance: 0)] && screen.saves == false)
        #expect(Self.press(&screen, .cancel) == [] && !screen.isStartingAnew)
        #expect(Self.press(&screen, .enter) == [.fade(.covers), .sound(.accepts, balance: 0)])
        #expect(screen.isStartingAnew && Self.press(&screen, .left) == [] && screen.saves == false)
        #expect(Self.press(&screen, .left, on: .black) == [.leave])
        #expect(screen.frame == 8 && screen.turn == 64)
    }
}
