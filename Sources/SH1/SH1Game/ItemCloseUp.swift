import SH1Assets

/// A thing in front of the camera, over the picture of the room.
package struct ItemCloseUp: Equatable, Sendable {
    package let item: StoryItem
    /// From 0 to 1.
    package let scale: Float
    /// Radians around the vertical axis.
    package let angle: Float
}
