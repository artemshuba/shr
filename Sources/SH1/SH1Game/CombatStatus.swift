import SH1Assets

/// The state of the practice encounter, for the menus and the tests.
package struct CombatStatus: Equatable, Sendable {
    package let rules: CombatRules
    package let weapon: Weapon
    package let rounds, reserve, powerSeconds: Int?
    package let unlimited: Bool
    package let hp, enemies: Int
    package let reloading: Bool
    /// Whether the flashlight is on, or nil by day.
    package let flashlight: Bool?

    package var isOver: Bool { hp == 0 || enemies == 0 }
}
