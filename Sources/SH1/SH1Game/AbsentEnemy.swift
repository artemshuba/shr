import SH1Assets

/// A slot without an enemy. The others keep their numbers around it.
struct AbsentEnemy: CombatEnemy {
    /// Far outside every map, in metres.
    private static let nowhere: Float = 100_000

    var blood: BloodSource? { .harry }
    var position: SIMD3<Float> { SIMD3(repeating: Self.nowhere) }
    var facing: Int { 0 }
    var healthQ12: Int { -1 }
    var body: BodyVolume { BodyVolume(center: position, bottom: Self.nowhere, top: Self.nowhere, radius: 0) }
    var cylinder: ActorCylinder { ActorCylinder(point: point, bottom: Self.nowhere, top: Self.nowhere, radius: 0) }
    var lowAimPriority: Bool { false }
    var hasDetectedPlayer: Bool { false }
    var leaping: Bool { false }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: 0) }
    var figure: EnemyFigure? { nil }

    mutating func take(_ damage: EnemyDamage) {}

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? { nil }
}
