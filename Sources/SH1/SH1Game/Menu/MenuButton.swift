/// What a button means to the screens that take the place of the world.
package enum MenuButton: Hashable, CaseIterable, Sendable {
    case up, down, left, right
    /// Start and Cross of the original pad.
    case enter
    /// Cross alone, which ends a look at a thing.
    case action
    /// Triangle, Circle and Square of the original pad.
    case cancel
    /// The buttons that open the inventory and the paper map also close them.
    case inventory, map
    /// The shoulder buttons, which hide where Harry is on the paper map.
    case leftShoulder, rightShoulder
}
