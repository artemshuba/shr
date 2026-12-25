import SH1Assets

/// How good a finished game was: Ranking_EvaluateScore.
package struct GameResult: Sendable, Equatable {
    /// `e_GameEndingFlags`
    package enum Ending: Int, Sendable { case goodPlus = 1, good = 2, badPlus = 4, bad = 8, ufo = 16 }

    /// The parts of the score. The best value of each is gold: `g_Ranking_TextColors`.
    package enum Part: Sendable, Hashable {
        case ending, items, saves, continues, time, clearedGames, specialItems, shooting, kills
    }

    /// Hundredths of all shots.
    package struct ShootingStyle: Sendable, Equatable {
        package let short, middle, long, blind: Int

        /// Nil without a single shot.
        init?(_ fights: FightCount) {
            guard fights.shots > 0 else { return nil }

            short = fights.closeShots * 100 / fights.shots
            middle = (fights.middleShots + fights.darkShots) * 100 / fights.shots
            long = fights.longShots * 100 / fights.shots
            blind = 100 - short - middle - long
        }

        var points: Int {
            let sum = short + middle * 2 + long * 3 - blind * 4
            return (sum / 10).clamped(0...10)
        }
    }

    private static let highestScore = 100, mostSaves = 999
    /// The scores that turn the beam of the Hyper Blaster yellow and green.
    private static let yellowScore = 80, greenScore = 100
    /// Points that the lowest difficulty costs.
    private static let easyPenalty = 5
    /// The most points of the kills.
    private static let mostKillPoints = 30

    package let difficulty: CombatDifficulty
    package let ending: Ending?
    package let clearedGames, saves, continues, items, specialItems: Int
    /// The whole time of the game.
    package let seconds: Int
    /// Metres.
    package let walked, ran: Int
    package let shootingKills, fightingKills: Int
    package let style: ShootingStyle?
    /// What the next game offers: `g_Ranking_ExtraItemFlags`.
    package let prizes: Set<StoryItem>
    /// The parts with the best value.
    package private(set) var gold = Set<Part>()
    /// Of 100: `g_Ranking_Score`.
    package private(set) var score = 0

    /// The color of the Hyper Blaster's beam in the next game.
    var beam: BlasterColor { score >= Self.greenScore ? .green : score >= Self.yellowScore ? .yellow : .red }

    /// - Parameters:
    ///   - playthrough: With this game among the finished ones.
    ///   - ending: `currentEndingFlags`
    ///   - saves: `savegameCount`
    ///   - seconds: `gameplayTimer`
    ///   - seenEndings: `extraOptionsEnabled`, with the ending of this game.
    ///   - hasBlaster: Whether Harry carries the Hyper Blaster.
    init(
        _ playthrough: Playthrough, ending: Int, saves: Int, seconds: Double, seenEndings: Int, hasBlaster: Bool
    ) {
        difficulty = playthrough.difficulty
        self.ending = Ending(rawValue: ending)
        clearedGames = playthrough.clearedGames
        self.saves = min(saves, Self.mostSaves)
        continues = playthrough.continues
        items = playthrough.items
        specialItems = playthrough.countedSpecialItems
        self.seconds = Int(seconds)
        walked = Int(playthrough.way.walked)
        ran = Int(playthrough.way.ran)
        shootingKills = playthrough.fights.shootingKills
        fightingKills = playthrough.fights.fightingKills
        style = ShootingStyle(playthrough.fights)
        prizes = NextGame.prizes(for: seenEndings, hasBlaster: hasBlaster || ending == Ending.ufo.rawValue)

        judge(specialAttacks: playthrough.fights.specialAttacks)
    }

    // MARK: - Score

    private mutating func judge(specialAttacks: Int) {
        let endingPoints =
            switch ending {
            case .goodPlus: 10
            case .good: 5
            case .badPlus: 3
            case .bad: 1
            case .ufo, nil: 0
            }
        add(endingPoints, best: 10, for: .ending)
        add(min(10, items / 15), best: 10, for: .items)
        add(Self.points(for: saves, below: [(3, 5), (6, 4), (11, 3), (21, 2), (31, 1)]), best: 5, for: .saves)
        add(Self.points(for: continues, below: [(2, 5), (4, 4), (6, 3), (8, 2), (10, 1)]), best: 5, for: .continues)

        let minutes = seconds / 60
        add(Self.points(for: minutes, below: [(90, 10), (180, 5), (240, 3), (360, 2), (720, 1)]), best: 10, for: .time)
        add(min(5, clearedGames) * 2, best: 10, for: .clearedGames)
        add(min(5, specialItems) * 2, best: 10, for: .specialItems)
        add(style?.points ?? 10, best: 10, for: .shooting)
        add(killPoints(specialAttacks: specialAttacks), best: Self.mostKillPoints, for: .kills)

        if difficulty == .easy { score -= Self.easyPenalty }
        score = score.clamped(0...Self.highestScore)
    }

    private mutating func add(_ points: Int, best: Int, for part: Part) {
        score += points
        if points == best { gold.insert(part) }
    }

    /// - Parameter steps: The points for a value below each of these.
    private static func points(for value: Int, below steps: [(limit: Int, points: Int)]) -> Int {
        steps.first { value < $0.limit }?.points ?? 0
    }

    /// The weapons that only a later game has make every kill count for less. The worse kind of kills counts in full,
    /// the better one half.
    private func killPoints(specialAttacks: Int) -> Int {
        let share = max(0, specialAttacks - 15 - clearedGames * 5) + 5
        // Who has never fired gets as much as for a hundred kills.
        var shooting = (style == nil ? 100 : shootingKills) / share, fighting = fightingKills / share
        if fighting < shooting { shooting /= 2 } else { fighting /= 2 }
        return min(Self.mostKillPoints, shooting + fighting)
    }
}
