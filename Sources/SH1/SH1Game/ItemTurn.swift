import SH1Assets

/// Gfx_PickupItemAnimate: a thing grows in front of the camera, stands and then turns.
struct ItemTurn: Sendable {
    /// Q12. The model reaches its size in a quarter of a second.
    private static let fullScale = 4096, halfScale = 2048

    let item: StoryItem
    private var growth = 0
    /// `g_Items_PickupAnimState`
    private var stage = 0
    private var angle = 0
    /// The model of the last picture.
    private(set) var closeUp: ItemCloseUp

    /// Whether the thing has reached its size.
    var isThere: Bool { stage > 0 }

    init(_ item: StoryItem) {
        self.item = item
        closeUp = ItemCloseUp(item: item, scale: 0, angle: 0)
    }

    mutating func advance(raw: Int) {
        var scale = Self.fullScale
        switch stage {
        case 0:
            if growth >= Self.halfScale { stage = 1 }
            scale = growth * 2
            angle = 0
        case 1: stage = 2
        default: break
        }

        closeUp = ItemCloseUp(item: item, scale: Float(scale) / 4096, angle: Float(angle) * .pi / 2048)
        growth = min(Self.halfScale, growth + raw * 2)
        angle += raw >> 1
    }
}
