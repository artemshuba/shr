import simd

/// The arm that holds up the lighter while Harry walks. The end of the bone update in player_control.c turns three
/// bones after their animation.
enum LighterArm {
    /// In each joint's own space: the right upper arm, forearm and hand.
    static let turns: [Int: simd_float3x3] = [
        8: CombatBone.rotation(pitch: 720, yaw: -100).basis,
        9: CombatBone.rotation(pitch: 256, yaw: -350, roll: -160).basis,
        10: CombatBone.rotation(pitch: 0, yaw: 0, roll: 150).basis,
    ]
}
