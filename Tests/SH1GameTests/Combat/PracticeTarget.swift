import SHCore
import SH1Assets
import simd
@testable import SH1Game

/// An enemy that takes every hit and stays where it is.
struct PracticeTarget: CombatEnemy {
    enum Awareness {
        case aware, unaware
        /// It notices Harry on the update that hurts it.
        case notices
    }

    let position: SIMD3<Float>
    let awareness: Awareness
    private(set) var takenQ12 = 0
    private(set) var push = SIMD3<Float>.zero
    private(set) var hits = 0

    /// Its blood has one particle for every weapon, and none without room for it.
    let blood: BloodSource? = .bloodsucker
    let facing = 0
    let healthQ12 = 30000 * 4096
    let lowAimPriority = false
    let leaping = false
    let cameraAnchor = CameraAnchor(lift: 0)
    let figure: EnemyFigure? = nil

    var hasDetectedPlayer: Bool { awareness == .aware || awareness == .notices && hits > 0 }
    var body: BodyVolume { BodyVolume(center: position + [0, 1, 0], bottom: 0.875, top: 1.125, radius: 0.125) }
    var cylinder: ActorCylinder { .harry(position) }

    /// `z` is the distance ahead of Harry in Q12.
    init(z: Int, awareness: Awareness = .aware) {
        position = [0, 0, -Float(z) / 4096]
        self.awareness = awareness
    }

    mutating func take(_ damage: EnemyDamage) {
        takenQ12 += damage.amountQ12
        push += damage.impulse
        hits += 1
    }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        nil
    }
}
