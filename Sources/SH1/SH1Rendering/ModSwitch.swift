/// A mod that the player can turn on and off.
package struct ModSwitch: Equatable, Sendable {
    /// Unique among the mods.
    package let title: String
    /// Whether it has an effect only with ``LightingMode/enhanced``.
    package let needsEnhancedLighting: Bool
    /// Whether it is on until the player chooses otherwise.
    package let isShownFirst: Bool

    package init(_ title: String, needsEnhancedLighting: Bool = false, isShownFirst: Bool = false) {
        self.title = title
        self.needsEnhancedLighting = needsEnhancedLighting
        self.isShownFirst = isShownFirst
    }
}
