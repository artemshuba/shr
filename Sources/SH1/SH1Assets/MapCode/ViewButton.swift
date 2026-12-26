/// The view button and the options for it, as the functions of a map read them.
package struct ViewButton: Sendable, Equatable {
    /// Whether the player holds it in this picture, whatever ``isReversed`` makes of that.
    package private(set) var isHeld = false
    /// The same for the picture before.
    package private(set) var wasHeld = false
    /// `extraViewCtrl`: the camera shows the other view until the player holds the button.
    package var isReversed = false
    /// `extraViewMode`: the other view is the one through Harry's eyes.
    package var showsSelfView = false

    package init() {}

    /// vcPreSetDataInVC_WORK, once for each picture in which time passes.
    package mutating func update(isHeld: Bool) {
        wasHeld = self.isHeld
        self.isHeld = isHeld
    }
}

extension ConsoleMemory {
    private typealias Flag = ConsoleLayout.CameraFlag
    private typealias Game = ConsoleLayout.Game

    mutating func write(_ button: ViewButton) {
        let flags = (button.isHeld ? Flag.viewButton : 0) | (button.wasHeld ? Flag.lastViewButton : 0)
        write(flags, at: ConsoleLayout.Address.cameraFlags)
        write(UInt8(button.isReversed ? 1 : 0), at: ConsoleLayout.Address.game &+ Game.reversesView)
        write(UInt8(button.showsSelfView ? 1 : 0), at: ConsoleLayout.Address.game &+ Game.usesSelfView)
    }
}
