import SH1Assets
import SH1Game

/// Where the game starts, as the command line asks for it.
struct StartArguments {
    private static let bosses: KeyValuePairs<String, CombatOpponents> = [
        "--boiler-room": .splitHead, "--mall": .twinfeeler, "--roof": .floatstinger, "--carousel": .monsterCybil,
        "--incubator": .monsterIncubator, "--incubus": .incubus,
    ]

    /// Nil for the logos and the main menu.
    let location: Location?
    /// Who waits there in a practice fight. Nil for the usual ones of the place.
    let opponents: CombatOpponents?
    let isCombat: Bool
    /// Whether the options have the pages for those who work on the game.
    let isDeveloper: Bool

    /// `--cafe`, `--town` or `--map 1_02` names a place. `--boiler-room`, `--mall`, `--roof`, `--carousel`,
    /// `--incubator`, `--incubus` and `--combat` start a practice fight. `--developer` goes with all of them.
    init(_ arguments: [String]) {
        opponents = Self.bosses.first { arguments.contains($0.key) }?.value
        let code = arguments.firstIndex(of: "--map").flatMap { arguments.dropFirst($0 + 1).first }
        if let opponents {
            location = opponents.location
        } else if let place = code.flatMap(Location.init(code:)) {
            location = place
        } else if arguments.contains("--town") {
            location = .town
        } else {
            location = arguments.contains("--cafe") ? .cafe : nil
        }
        isDeveloper = arguments.contains("--developer")
        isCombat = opponents != nil || arguments.contains("--combat")
    }
}
