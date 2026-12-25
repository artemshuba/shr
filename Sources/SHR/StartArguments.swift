import SH1Assets

/// Where the game starts, as the command line asks for it.
struct StartArguments {
    let location: Location
    let isCombat: Bool

    /// `--cafe`, `--town` or `--map 1_02` names a place. `--boiler-room`, `--mall` and `--combat` start a practice fight.
    init(_ arguments: [String]) {
        let arena: Location? =
            arguments.contains("--boiler-room") ? .boilerRoom : arguments.contains("--mall") ? .mall : nil
        let code = arguments.firstIndex(of: "--map").flatMap { arguments.dropFirst($0 + 1).first }
        if let arena {
            location = arena
        } else if let place = code.flatMap(Location.init(code:)) {
            location = place
        } else if arguments.contains("--town") {
            location = .town
        } else {
            location = arguments.contains("--cafe") ? .cafe : .opening
        }
        isCombat = arena != nil || arguments.contains("--combat")
    }
}
