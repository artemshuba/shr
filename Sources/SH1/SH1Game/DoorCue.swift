/// A one-shot door sound of the last update.
package enum DoorCue: Equatable, Sendable {
    /// The gate that leads to another room.
    case opens
    case isLocked(pan: Float)
}
