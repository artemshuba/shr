import SH1Assets

/// `s_InventoryItem`: one place of the inventory.
struct InventorySlot: Sendable, Equatable {
    static let empty = InventorySlot(item: nil, count: 0)

    /// Nil for an empty place.
    var item: StoryItem?
    /// How many there are, or the rounds in a gun.
    var count: Int
    var command = InventoryCommand.empty

    init(item: StoryItem?, count: Int) {
        self.item = item
        self.count = count
    }
}
