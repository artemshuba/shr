import SHCore
import SH1Assets

/// What a button means to the game, whichever device it is on.
package enum PlayerAction: Hashable, Sendable {
    case move(Control), run, aim
    /// Starts running until the stick returns or the next press.
    case toggleRun
    /// Checks the surroundings and answers prompts. The original shares one button with ``attack``.
    case interact
    case attack
    case reload, select(Weapon), nextWeapon, previousWeapon
    case flashlight
    case skip, pause
    /// Says no to a question.
    case decline
    /// Opens the inventory or the paper map, and works in every screen that covers the world.
    case menu(MenuButton)

    /// The game reads these as levels. The rest act on the press.
    package var isContinuous: Bool {
        switch self {
        case .move, .run, .aim: true
        case .toggleRun, .interact, .attack, .reload, .select, .nextWeapon, .previousWeapon, .flashlight, .skip,
            .decline, .pause, .menu:
            false
        }
    }
}
