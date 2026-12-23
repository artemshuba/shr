/// What the movement directions are relative to.
package enum MovementStyle: String, CaseIterable, Sendable {
    /// Up walks forward and left and right turn Harry, as in the original.
    case original
    /// Custom. Harry turns to where the direction points on screen and walks there.
    case cameraRelative
}
