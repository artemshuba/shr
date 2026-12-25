/// The results after the credits and the question about the next game: the last steps of GameState_ItemScreens_Update.
/// One tick is one picture of the PAL original.
package struct ResultsScreen: Sendable {
    /// `gameStateSteps[1]` from 21 to 25
    private enum Step: Sendable, Equatable { case start, reads, asks, leaves }

    /// Of 4096 for a whole turn, with every picture: Gfx_Results_ItemsPosition.
    private static let turnStep = 8, wholeTurn = 4096

    package let result: GameResult
    /// What the next game starts from.
    let nextGame: SaveRecord
    /// The answer that is chosen. Nil while the results are still on the screen.
    package private(set) var saves: Bool?
    /// Pictures since the screen has opened.
    package private(set) var frame = 0
    private(set) var effects = [MenuEffect]()
    private var step = Step.start

    /// How far the things have turned around the upright axis, of 4096.
    package var turn: Int { frame * Self.turnStep % Self.wholeTurn }

    /// `gameStateSteps[1]` is 25: the music ends with the picture.
    var isStartingAnew: Bool { step == .leaves && saves == false }

    init(_ result: GameResult, nextGame: SaveRecord) {
        self.result = result
        self.nextGame = nextGame
    }

    mutating func tick(_ pad: MenuPad, screen: BlackScreen) {
        effects = []
        frame += 1
        switch step {
        case .start:
            effects.append(.fade(.reveals))
            step = .reads
        case .reads:
            guard pad.hasClicked(.enter) else { return }

            saves = true
            step = .asks
        case .asks: answer(pad)
        case .leaves: if screen.isBlack { effects.append(.leave) }
        }
    }

    private mutating func answer(_ pad: MenuPad) {
        if pad.hasClicked(.left) || pad.hasClicked(.right) {
            saves?.toggle()
            effects.append(.sound(.choice, balance: 0))
        }
        if pad.hasClicked(.enter) {
            effects += [.fade(.covers), .sound(.accepts, balance: 0)]
            step = .leaves
        }
    }
}
