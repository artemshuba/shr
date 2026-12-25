import SH1Assets

/// Where the game starts, as the command line asks for it.
struct StartArguments {
    let location: Location
    let isCombat: Bool

    /// `--cafe`, `--town` or `--map 1_02` names a place. `--boiler-room` and `--combat` start a practice fight.
    init(_ arguments: [String]) {
        let isArena = arguments.contains("--boiler-room")
        let code = arguments.firstIndex(of: "--map").flatMap { arguments.dropFirst($0 + 1).first }
        if isArena {
            location = .boilerRoom
        } else if let place = code.flatMap(Location.init(code:)) {
            location = place
        } else if arguments.contains("--town") {
            location = .town
        } else {
            location = arguments.contains("--cafe") ? .cafe : .opening
        }
        isCombat = isArena || arguments.contains("--combat")
    }
}
