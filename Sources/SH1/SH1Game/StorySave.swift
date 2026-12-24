import SH1Assets

/// What the original keeps in a save, and takes from one map to the next.
package struct StorySave: Sendable {
    /// The event flags, which all maps share.
    let flags: Set<Int>
    let position: SIMD2<Float>
    let yaw: Float
    /// Whether the camera waits in the doorway first.
    var hasDoorCamera = false
    let belongings: Belongings
    let condition: StoryCondition
}
