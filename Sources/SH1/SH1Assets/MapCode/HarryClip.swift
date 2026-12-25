/// What Harry does in a scene that a function of the map directs.
package struct HarryClip: Sendable, Equatable {
    /// The number of the clip among those of the map and of every map.
    package let id: Int
    package let keys: ClosedRange<Int>
    /// Keys a second. Negative for a clip that runs backwards.
    package let rate: Double
    package let loops: Bool
    /// How fast the clip takes over from the pose before it, in parts of the pose a second. Nil if it has.
    package let blendRate: Double?
}
