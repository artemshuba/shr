/// What `s_Savegame` keeps of Harry's attacks and of the enemies that he has killed.
package struct FightCount: Codable, Equatable, Sendable {
    /// `rankingShotType` of Combat_AttackUpdate.
    enum Attack: Sendable {
        /// A shot of the handgun or the rifle at an enemy, by its distance.
        case closeShot, middleShot, longShot
        /// The same in the dark, where the distance does not matter.
        case darkShot
        /// A shot at nobody, and every shot of the shotgun.
        case blindShot
        case blaster
        /// The rock drill, the chainsaw and the katana.
        case specialBlade
    }

    /// The caps of func_8009151C and func_800914C4.
    private static let mostAttacks = 50_000, mostKills = 4_000

    /// `firedShotCount`
    private(set) var shots = 0
    /// `closeRangeShotCount`, `midRangeShotCount` and `longRangeShotCount`
    private(set) var closeShots = 0, middleShots = 0, longShots = 0
    /// `field_26C`
    private(set) var darkShots = 0
    /// `field_278`: the attacks with the weapons that only a later game has.
    private(set) var specialAttacks = 0
    /// `rangedKillCount` and `meleeKillCount`
    private(set) var shootingKills = 0, fightingKills = 0

    init() {}

    /// Counts for the tests of the score.
    init(
        shots: Int, close: Int = 0, middle: Int = 0, long: Int = 0, dark: Int = 0, special: Int = 0,
        shootingKills: Int = 0, fightingKills: Int = 0
    ) {
        self.shots = shots
        closeShots = close
        middleShots = middle
        longShots = long
        darkShots = dark
        specialAttacks = special
        self.shootingKills = shootingKills
        self.fightingKills = fightingKills
    }

    /// func_8009151C
    mutating func add(_ attack: Attack) {
        if attack != .specialBlade { shots = Self.next(shots) }
        switch attack {
        case .closeShot: closeShots = Self.next(closeShots)
        case .middleShot: middleShots = Self.next(middleShots)
        case .longShot: longShots = Self.next(longShots)
        case .darkShot: darkShots = Self.next(darkShots)
        case .blindShot: break
        case .blaster, .specialBlade: specialAttacks = Self.next(specialAttacks)
        }
    }

    /// func_800914C4
    mutating func addKill(isShot: Bool) {
        if isShot {
            shootingKills = min(Self.mostKills, shootingKills + 1)
        } else {
            fightingKills = min(Self.mostKills, fightingKills + 1)
        }
    }

    /// The counts of a fight join those of the whole game.
    mutating func add(_ other: Self) {
        guard other != Self() else { return }

        for path in [\Self.shots, \.closeShots, \.middleShots, \.longShots, \.darkShots, \.specialAttacks] {
            self[keyPath: path] = min(Self.mostAttacks, self[keyPath: path] + other[keyPath: path])
        }
        for path in [\Self.shootingKills, \.fightingKills] {
            self[keyPath: path] = min(Self.mostKills, self[keyPath: path] + other[keyPath: path])
        }
    }

    private static func next(_ count: Int) -> Int { min(mostAttacks, count + 1) }
}
