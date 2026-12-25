/// How far Harry is in a clip.
package struct HarryMotion: Sendable, Equatable {
    package let clip: HarryClip
    /// Whether the clip stands still.
    package let isHeld: Bool
    /// The key that the clip has reached, with a fraction.
    package let key: Double
    /// How much of the pose belongs to the clip, from 0 to 1.
    package let share: Double
}
