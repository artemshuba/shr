import SH1Assets

/// Savegame values in bodyprog/game.h. Durations use the player's Q12 clock.
package enum CombatDifficulty: Int, CaseIterable, Codable, Sendable {
    case easy = -1, normal, hard

    var protection: Int {
        switch self {
        case .easy: 20480
        case .normal: 10240
        case .hard: 7372
        }
    }

    /// Player_ReceiveDamage applies the opening map override before the difficulty switch.
    func damage(_ amount: Int, at location: Location) -> Int {
        if location == .opening { return amount * 2 }
        switch self {
        case .easy: return (amount * 3) >> 2
        case .normal: return amount
        case .hard: return (amount * 6) >> 2
        }
    }

    /// Savegame_EnemyStateUpdate runs on entry into a fall, including a nonfatal one.
    func removesEnemy(random: inout CombatRandom) -> Bool {
        self != .hard || random.randomQ12(.enemyState) >= 1228
    }
}

/// Game_HyperBlasterBeamColorGet selects one of three levels from the
/// high bits of the special-item count. Practice supplies it directly.
package enum BlasterColor: Int, CaseIterable, Sendable {
    case red, yellow, green
}

/// The two light environments of Combat Test.
package enum TimeOfDay: CaseIterable, Sendable {
    /// WORLD_ENV_PRESETS[1], as in the opening. The flashlight is not allowed.
    case day
    /// WORLD_ENV_PRESETS[6] and [3], which the dark street maps use without and with the flashlight.
    case night
}

/// Settings used when creating the practice encounter. The later town option
/// supplies event 134 to Groaner_Init without advancing the story save.
package struct CombatRules: Equatable, Sendable {
    package var difficulty: CombatDifficulty
    package var opponents: CombatOpponents
    package var laterTown: Bool
    package var time: TimeOfDay
    package var blasterColor: BlasterColor
    var aim = AimRules()
    package var extraAutoAiming: Bool {
        get { aim.extraAutoAiming }
        set { aim.extraAutoAiming = newValue }
    }

    package init(
        difficulty: CombatDifficulty = .normal, opponents: CombatOpponents = .groaners, laterTown: Bool = false,
        time: TimeOfDay = .day, blasterColor: BlasterColor = .red
    ) {
        self.difficulty = difficulty
        self.opponents = opponents
        self.laterTown = laterTown
        self.time = time
        self.blasterColor = blasterColor
    }
}
