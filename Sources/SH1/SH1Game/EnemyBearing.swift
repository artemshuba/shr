import Foundation

/// Math_Vector2MagCalcSafeQ6 truncates before measuring horizontal distance.
struct EnemyBearing {
    let distance, heading, turn: Int

    init(_ difference: SIMD3<Int>, yaw: Int) {
        let x = difference.x >> 6, z = difference.z >> 6
        distance = Int(sqrt(Double(x * x + z * z))) << 6
        heading = CombatAngles.angle(difference.x, difference.z)
        turn = GroanerMovement.signed(heading - yaw)
    }
}
