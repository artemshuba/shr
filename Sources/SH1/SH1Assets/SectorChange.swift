import SHCore

/// A sector of the map that gives way to another one in the middle of the story.
///
/// WorldMap_ChunkSet in the nightmare: THRF908 takes the place of THRF906, for the picture and for the collision.
package struct SectorChange: Sendable {
    static let courtyard = "THRF906"
    static let nightmare = "THRF908"

    /// The batches of the map that disappear.
    package let removed: Range<Int>
    /// What appears instead.
    package let batches: [MapScene.Batch]
    /// The obstacles of the whole map afterwards.
    package let barriers: [StreetBarrier]
    package let rayGrids: [IPDRayGrid]
}
