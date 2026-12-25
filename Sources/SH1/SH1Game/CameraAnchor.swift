/// The part of a CHARA_FILE_INFOS row that vcMakeFarWatchTgtPos reads. The
/// table keeps the offset in Q8, so every lift is a multiple of 16.
struct CameraAnchor: Equatable, Sendable {
    /// Q12 metres above the anchor.
    var lift: Int
    /// CameraAnchor_Floor. The native Q12 height of the floor below the enemy.
    /// CameraAnchor_Camera has the height here that the enemy asks for.
    /// Nil for CameraAnchor_Character, which follows the enemy itself.
    var floor: Int?
}
