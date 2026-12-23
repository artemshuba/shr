import Foundation
import SH1Assets

/// vcSetNearestEnemyDataInVC_WORK selects on horizontal distance.
/// The far-watch anchor follows the actor's current height, even in a leap,
/// unless its ``CameraAnchor`` stays on the floor.
struct CameraEnemy: Equatable, Sendable {
    let slot: Int
    let distance: Int  // Q12 metres
    let height: Int  // Q12, positive up
    let lift: Int  // Q12, above that height

    struct Actor {
        var position: SIMD3<Float>
        var health: Int
        var knockedDown: Bool
        var hidden = false
        var anchor = CameraAnchor()
    }

    struct Tracker: Sendable {
        private var deathTimes = [Int]()

        // vcSetAllNpcDeadTimer runs before the nearest-enemy scan.
        // Slots with exactly zero health remain eligible until released.
        mutating func update(
            center: SIMD2<Float>, elapsed: Int, aimedAt: Int?,
            count: Int, frozen: Bool = false, actor: (Int) -> Actor
        ) -> CameraEnemy? {
            if deathTimes.count != count { deathTimes = Array(repeating: 0, count: count) }
            let x = CameraEnemy.q(center.x), z = CameraEnemy.q(-center.y)
            var closest, active: CameraEnemy?
            for slot in 0..<count {
                let dog = actor(slot)
                deathTimes[slot] = dog.health > 0 ? 0 : min(40960, deathTimes[slot] + elapsed)
                guard !frozen, !dog.hidden, dog.health >= 0 || deathTimes[slot] <= 6144 else { continue }
                let dx = CameraEnemy.q(dog.position.x) - x
                let dz = CameraEnemy.q(-dog.position.z) - z
                let largest = max(abs(dx), abs(dz))
                guard largest < 15 * 4096 else { continue }
                // vwRet3DLength / Math_MagnitudeShiftGet. Keep signed
                // shifts in native coordinates before the square root.
                let shift = largest < 4 * 4096 ? 0 : 4
                let sx = dx >> shift, sz = dz >> shift
                let distance = Int(sqrt(Double(sx * sx + sz * sz))) << shift
                guard distance < 15 * 4096 else { continue }
                let height = dog.anchor.floor.map { -$0 } ?? CameraEnemy.q(dog.position.y)
                let candidate = CameraEnemy(slot: slot, distance: distance, height: height, lift: dog.anchor.lift)
                if distance < (closest?.distance ?? .max) { closest = candidate }
                if (!dog.knockedDown || aimedAt == slot) && distance < (active?.distance ?? .max) {
                    active = candidate
                }
            }
            return active ?? closest
        }
    }

    // vcMakeFarWatchTgtPos. Keep Harry's facing, shorten the usual
    // look-ahead and apply the offset of its CHARA_FILE_INFOS row.
    func farWatch(from subject: CameraSubject, size: CameraZone.Size) -> SIMD3<Float> {
        let reach = size == .tiny ? 11468 : (size == .small ? 22528 : 40960)
        let adjustment = distance < 6963 ? distance * -2867 / 6963 : -2867
        let ahead = max(1638, min(reach, distance + adjustment))
        let angle = Int((subject.yaw * 2048 / .pi).rounded())
        let x = Self.q(subject.center.x) + ((ahead * CombatAngles.sine(angle)) >> 12)
        let z = Self.q(-subject.center.y) + ((ahead * CombatAngles.sine(angle + 1024)) >> 12)
        let y = max(height + lift, Self.q(subject.floor) + 2048 - (distance >> 1))
        return SIMD3<Float>(Float(x), Float(y), Float(-z)) / 4096
    }

    private static func q(_ n: Float) -> Int { Int((n * 4096).rounded()) }
}
