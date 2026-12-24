import SH1Assets

/// Encounter values for the HUD and menus.
package struct CombatStatus: Equatable, Sendable {
    package let rules: CombatRules
    package let weapon: Weapon
    package let rounds, reserve, powerSeconds: Int?
    package let unlimited: Bool
    package let hp, enemies: Int
    package let reloading, hit, hurt: Bool
    /// Whether the flashlight is on, or nil by day.
    package let flashlight: Bool?

    package var isOver: Bool { hp == 0 || enemies == 0 && rules.opponents.areReady }
}
