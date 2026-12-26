import SH1Assets
import SH1Game

/// The pages for those who work on the game. Only ``isDeveloper`` shows them.
extension Session {
    var developerPages: [HostPage] {
        [
            HostPage(id: .developer, title: "Developer", isListed: false, settings: developerSettings),
            HostPage(id: .locations, title: "Locations", isListed: false, settings: locationSettings),
            HostPage(id: .combat, title: "Combat Test", isListed: false, settings: combatSettings),
            HostPage(id: .opponents, title: "Opponents", isListed: false, settings: opponentSettings),
        ]
    }

    private var developerSettings: [HostSetting] {
        [
            .link("Locations", to: .locations),
            .link("Combat Test", to: .combat),
            .action("free camera", "Free Camera", isEnabled: game != nil) { [weak self] in
                self?.game?.controlHarry(false)
            },
            .action("restart", "Restart Scene", isEnabled: game != nil) { [weak self] in self?.restart() },
            .action("frame", "Save Frame", isEnabled: game != nil) { [weak self] in self?.export() },
        ]
    }

    private var locationSettings: [HostSetting] {
        let isPractice = game?.combatStatus != nil
        return Location.all.map { place in
            .action(
                "location \(place.code)", "\(place.code) \(place.title)",
                isEnabled: isPractice || place != game?.map.location
            ) { [weak self] in self?.select(place) }
        }
    }

    // MARK: - Combat Test

    /// The rules hold from the next fight on, and from the next restart of this one.
    private var combatSettings: [HostSetting] {
        [
            .link("Start Against", to: .opponents),
            .choice(
                "difficulty", "Difficulty", ["Easy": .easy, "Normal": .normal, "Hard": .hard],
                current: practiceRules.difficulty
            ) { [weak self] in self?.practiceRules.difficulty = $0 },
            .choice("time", "Time", ["Day": .day, "Night": .night], current: practiceRules.time) {
                [weak self] in self?.practiceRules.time = $0
            },
            .choice(
                "blaster", "Hyper Blaster", ["Red": .red, "Yellow": .yellow, "Green": .green],
                current: practiceRules.blasterColor
            ) { [weak self] in self?.practiceRules.blasterColor = $0 },
            .toggle("later town", "Later Town Speed", isOn: practiceRules.laterTown) {
                [weak self] in self?.practiceRules.laterTown = $0
            },
            .toggle("ammunition", "Unlimited Ammo", isOn: hasUnlimitedAmmunition) {
                [weak self] in self?.hasUnlimitedAmmunition = $0
            },
        ]
    }

    private var opponentSettings: [HostSetting] {
        CombatOpponents.allCases.map { opponents in
            .action("fight \(opponents.title)", opponents.title) { [weak self] in
                self?.startCombat(against: opponents)
            }
        }
    }

    /// Starts the practice encounter in the place where its opponents fight.
    private func startCombat(against opponents: CombatOpponents) {
        practiceRules.opponents = opponents
        if game?.combatStatus != nil, game?.map.location == opponents.location {
            restart()
        } else {
            select(opponents.location, combat: true, rules: practiceRules)
        }
    }
}
