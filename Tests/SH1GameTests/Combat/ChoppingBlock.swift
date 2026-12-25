import SHCore
import simd
@testable import SH1Assets
@testable import SH1Game

/// An enemy that takes every cut and stays where it is.
struct ChoppingBlock: CombatEnemy {
    let position: SIMD3<Float>
    private(set) var takenQ12 = 0

    let blood: BloodSource? = .scratcher
    let facing = 0
    let healthQ12 = 4096
    let lowAimPriority = false
    let hasDetectedPlayer = true
    let leaping = false
    let cameraAnchor = CameraAnchor(lift: 0)
    let figure: EnemyFigure? = nil
    var body: BodyVolume { BodyVolume(center: position + [0, 0.8, 0], bottom: 0, top: 1.6, radius: 0.3) }
    var cylinder: ActorCylinder { .harry(position) }

    init(_ position: SIMD3<Float>) {
        self.position = position
    }

    mutating func take(_ damage: EnemyDamage) {
        takenQ12 += damage.amountQ12
    }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        nil
    }
}
