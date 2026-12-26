/// What the player has done on a ``SettingsPage``.
package enum SettingsRequest: Equatable, Sendable {
    case choose(SettingsPage.Entry.ID, Int)
    case perform(SettingsPage.Entry.ID)
}
