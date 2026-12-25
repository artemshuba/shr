import SH1Assets

/// What the inventory needs to know of the world around it.
struct InventoryContext: Sendable {
    /// WorldEnv_IsWorldLit
    var isLit = true
    /// `isFlashlightUnavailable`: the map takes no notice of the flashlight.
    var ignoresFlashlight = false
    var hasPaperMap = false
    /// Whether Harry has found the map of the town, where the key of the antique shop leaves a mark.
    var hasTownMap = false
    /// `g_ItemTriggerItemIds`: what the events around Harry wait for.
    var wantedItems = Set<StoryItem>()
    /// The letters in the name and in the description of each thing.
    var letters = [StoryItem: (name: Int, text: Int)]()
    var difficulty = CombatDifficulty.normal
}
