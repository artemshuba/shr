/// The entries of the main page: `e_MainOptionsMenuEntry`. The pages of ``SettingsPage`` follow them.
package enum OptionEntry: Int, CaseIterable, Sendable {
    case exit, brightness, controller, screenPosition
    case vibration, autoLoad, sound, musicVolume, effectsVolume, language
}

/// The entries of the second page: `e_ExtraOptionsMenuEntry`. The last two are rewards.
package enum ExtraOptionEntry: Int, CaseIterable, Sendable {
    case weaponControl, bloodColor, viewControl, retreatTurn, movement, autoAiming
    case viewMode, bulletFactor

    /// How many there are without a reward.
    static let plainCount = 6
}
