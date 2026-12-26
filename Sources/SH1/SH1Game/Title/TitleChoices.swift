import SH1Assets

/// What the main menu remembers while the game runs.
package struct TitleChoices: Equatable, Sendable {
    /// `g_MainMenu_SelectedEntry`
    package var entry = TitleScreen.Entry.start
    /// `newGameSelectedDifficultyIdx`
    package var difficulty = CombatDifficulty.normal
    /// `g_Demo_ReproducedCount`: how often a demo or the first movie has come because nobody touched a button.
    private(set) var idleTurns = 0
    /// `g_Demo_DemoId`: the demo whose turn it is, by its place in ``DemoRecording/titleSequence``.
    private(set) var demo = 0
    /// `prevSavegameCount`: the saves that were on the card at the last look.
    var savesSeen = 0

    /// The demo that an idle menu plays. Nil if it is the turn of the first movie, which follows two demos.
    var nextDemo: Int? { (idleTurns + 1) % 3 != 0 ? DemoRecording.titleSequence[demo] : nil }

    package init() {}

    /// A finished game starts the count over: the end of GameState_ItemScreens_Update.
    package mutating func forgetIdleTurns() { idleTurns = 0 }

    mutating func takeIdleTurn() { idleTurns += 1 }

    /// Demo_SequenceAdvance, which each way back to the main menu calls: Game_WarmBoot.
    mutating func advanceDemo() { demo = (demo + 1) % DemoRecording.titleSequence.count }
}
