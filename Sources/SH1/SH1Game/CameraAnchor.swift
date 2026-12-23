/// The part of a CHARA_FILE_INFOS row that vcMakeFarWatchTgtPos reads.
///
/// The defaults are the Groaner's, CameraAnchor_Character with Q8(-0.7).
struct CameraAnchor: Equatable, Sendable {
    /// Q12 metres above the anchor.
    var lift = 179 * 16
    /// CameraAnchor_Floor. The native Q12 height of the floor below the enemy.
    var floor: Int?
}
