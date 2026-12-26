/// A screen that stops the game, on the clock of the PAL original.
struct GameMenu: Sendable {
    /// What follows the last picture of the game once that is black.
    enum Target: Sendable, Equatable {
        case map
        case options
        /// - Parameter place: `e_SaveLocationId`
        case save(place: Int)
    }

    /// `sysState` and `gameState`
    indirect enum Page: Sendable {
        /// A text over the world, which stands still. The target follows it, or nothing.
        case notice(MessageScene, Target?)
        case opening(Target)
        case inventory(InventoryScreen)
        /// - Parameter inventory: Where the player comes from. Nil for the game.
        case map(PaperMapScreen, inventory: InventoryScreen?)
        case saves(SaveScreen)
        /// - Parameter inventory: Where the player comes from. Nil for the game.
        case options(OptionsScreen, inventory: InventoryScreen?)
        case results(ResultsScreen)
        case paused(PauseScreen)
    }

    /// Pictures in a second.
    private static let frameRate = 50

    var page: Page
    private(set) var pad = MenuPad()
    /// Starts full, so that the first tick is a picture.
    private var phase = World.hz - frameRate

    /// Whether the world is out of sight.
    var hidesWorld: Bool {
        switch page {
        case .notice, .opening, .paused: false
        case .inventory, .map, .saves, .options, .results: true
        }
    }

    /// - Parameter held: What is down already. It counts as a press only after it has been up.
    init(_ page: Page, holding held: Set<MenuButton>) {
        self.page = page
        pad.update(held)
    }

    /// Counts one simulation tick. Returns true for those with a new picture.
    mutating func isFrame() -> Bool {
        phase += Self.frameRate
        guard phase >= World.hz else { return false }

        phase -= World.hz
        return true
    }

    mutating func read(_ input: MenuInput) {
        pad.update(input.buttons, pressed: input.pressedPad, stick: input.stick)
    }
}
