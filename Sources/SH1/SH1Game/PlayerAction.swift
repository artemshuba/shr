import SHCore
import SH1Assets

/// What a button means to the game, whichever device it is on.
package enum PlayerAction: Hashable, Sendable {
    case move(Control), run, aim
    /// Starts running until the stick returns or the next press.
    case toggleRun
    /// Checks the surroundings. The original shares one button with ``attack``.
    case interact
    case attack
    case reload, select(Weapon), nextWeapon, previousWeapon
    case flashlight
    case skip, pause
    /// Goes on with a text or a picture and answers a question: `controllerConfig.enter`.
    case accept
    /// The same, but says no: `controllerConfig.cancel`.
    case decline
    /// Opens the inventory, the paper map or the options, and works in every screen that covers the world.
    case menu(MenuButton)

    /// What one button does at once, of the actions that have an effect now.
    ///
    /// The menus of the original look at the same button under several names. The game reads one button for things in
    /// reach and for an attack, and one to accept and to skip. Of anything else only the first counts: skipping a scene
    /// must not go on to pause the game behind it.
    package static func performed(of accepted: [Self]) -> [Self] {
        guard let first = accepted.first else { return [] }

        switch first {
        case .menu(.up), .menu(.down), .menu(.left), .menu(.right): return [first]
        case .menu:
            return accepted.filter { if case .menu = $0 { true } else { false } }
        case .accept: return accepted.filter { $0 == .accept || $0 == .skip }
        case .interact: return accepted.filter { $0 == .interact || $0 == .attack }
        default: return [first]
        }
    }

    /// The game reads these as levels. The rest act on the press.
    package var isContinuous: Bool {
        switch self {
        case .move, .run, .aim: true
        case .toggleRun, .interact, .attack, .reload, .select, .nextWeapon, .previousWeapon, .flashlight, .skip,
            .accept, .decline, .pause, .menu:
            false
        }
    }
}
