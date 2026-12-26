import SH1Assets

/// Where the game starts, as the command line asks for it.
struct StartArguments {
    private static let arenas: KeyValuePairs<String, Location> = [
        "--boiler-room": .boilerRoom, "--mall": .mall, "--roof": .roof, "--carousel": .carousel,
        "--incubator": .nowhere,
    ]

    /// Nil for the logos and the main menu.
    let location: Location?
    let isCombat: Bool

    /// `--cafe`, `--town` or `--map 1_02` names a place. `--boiler-room`, `--mall`, `--roof`, `--carousel`,
    /// `--incubator` and `--combat` start a practice fight.
    init(_ arguments: [String]) {
        let arena = Self.arenas.first { arguments.contains($0.key) }?.value
        let code = arguments.firstIndex(of: "--map").flatMap { arguments.dropFirst($0 + 1).first }
        if let arena {
            location = arena
        } else if let place = code.flatMap(Location.init(code:)) {
            location = place
        } else if arguments.contains("--town") {
            location = .town
        } else {
            location = arguments.contains("--cafe") ? .cafe : nil
        }
        isCombat = arena != nil || arguments.contains("--combat")
    }
}
