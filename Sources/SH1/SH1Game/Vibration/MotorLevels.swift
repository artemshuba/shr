/// What the two motors in the controller do at one moment.
package struct MotorLevels: Equatable, Sendable {
    package static let off = MotorLevels()
    package static let full = 255

    /// The small motor only knows on and off.
    package var isSmallOn = false
    /// The large motor, up to ``full``.
    package var large = 0
}
