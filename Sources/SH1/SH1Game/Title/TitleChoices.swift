/// What the main menu remembers while the game runs.
package struct TitleChoices: Equatable, Sendable {
    /// `g_MainMenu_SelectedEntry`
    package var entry = TitleScreen.Entry.start
    /// `newGameSelectedDifficultyIdx`
    package var difficulty = CombatDifficulty.normal
    /// `prevSavegameCount`: the saves that were on the card at the last look.
    var savesSeen = 0

    package init() {}
}
