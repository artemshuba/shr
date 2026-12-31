/// A mod that the player can turn on and off. It is off until then.
package struct ModSwitch: Equatable, Sendable, Identifiable {
    /// Unique among the mods. The choice of the player is saved by it.
    package let id: String
    package let title: String
    /// What the mod does and where, in a line or two.
    package let summary: String
    /// Whether it has an effect only with ``LightingMode/enhanced``.
    package let needsEnhancedLighting: Bool
    /// Whether it only shows pictures that the player installs apart from the game.
    package let needsPictures: Bool

    package init(
        id: String, title: String, summary: String = "", needsEnhancedLighting: Bool = false,
        needsPictures: Bool = false
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.needsEnhancedLighting = needsEnhancedLighting
        self.needsPictures = needsPictures
    }
}
