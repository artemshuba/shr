/// The frame around what is selected, and the three that follow it: Gfx_Inventory_2dBackgroundDraw. The places are half
/// lines from the middle of the picture.
package struct SelectionFrames: Sendable {
    package struct Frame: Sendable, Equatable {
        package var low, high: SIMD2<Int>
    }

    /// Pictures from one place to the next.
    static let duration = 8
    /// By ``InventoryScreen/Selection``.
    private static let frames = [
        Frame(low: [-32, -52], high: [32, 76]), Frame(low: [-48, -216], high: [48, -72]),
        Frame(low: [-48, 201], high: [48, 225]), Frame(low: [-144, 201], high: [-48, 225]),
        Frame(low: [48, 201], high: [144, 225]), Frame(low: [48, -216], high: [144, -88]),
        Frame(low: [48, -216], high: [144, -88]), Frame(low: [-144, -216], high: [-48, -60]),
        Frame(low: [-48, -216], high: [144, 40]),
    ]
    private static let corners = [
        Frame(low: [-34, -56], high: [34, 80]), Frame(low: [-50, -220], high: [50, -68]),
        Frame(low: [-50, 197], high: [50, 229]), Frame(low: [-146, 197], high: [-46, 229]),
        Frame(low: [46, 197], high: [146, 229]), Frame(low: [46, -220], high: [146, -84]),
        Frame(low: [45, -220], high: [146, -84]), Frame(low: [-146, -220], high: [-46, -56]),
        Frame(low: [-50, -220], high: [146, 44]),
    ]

    /// The latest one first.
    package private(set) var trail: [Frame]
    /// The frame with open sides around a thing that stays selected, and the size of what it holds.
    package private(set) var corner: (frame: Frame, size: SIMD2<Int>)?

    init(_ selection: InventoryScreen.Selection) {
        trail = [Frame](repeating: Self.frames[selection.rawValue], count: 4)
    }

    /// - Parameter time: Pictures since the selection has changed, up to ``duration``.
    mutating func tick(from old: InventoryScreen.Selection, to new: InventoryScreen.Selection, time: Int) {
        let start = Self.frames[old.rawValue], end = Self.frames[new.rawValue]
        let cosine = CombatAngles.sine((time << 7) + 1024), share = (cosine * cosine * 16) >> 16
        func mix(_ first: SIMD2<Int>, _ second: SIMD2<Int>) -> SIMD2<Int> {
            second &+ ((first &- second) &* share) &>> 12
        }

        trail.removeLast()
        trail.insert(Frame(low: mix(start.low, end.low), high: mix(start.high, end.high)), at: 0)
        corner = time == Self.duration ? (Self.corners[new.rawValue], end.high &- end.low) : nil
    }
}
