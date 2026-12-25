import SH1Assets
import simd

/// Chara_Padlock: the lock on the gate of the bridge control room. Weapons and aim take it for an enemy.
struct Padlock: CombatEnemy {
    /// The slot behind those of the enemies, which nothing else uses.
    static let slot = 5
    /// 400, Q12.
    static let fullHealth = 400 * 4096
    /// In the original's space, Q12: 262 metres west and 104 south, as high as Harry's chest.
    static let place = SIMD3(-262 * 4096, -4505, -104 * 4096)

    /// The metres above and below ``place`` in which a weapon hits, and the radii against weapons and bodies.
    private static let halfHeight: Float = 0.2, reach: Float = 0.5, thickness: Float = 0.05
    /// `WEAPON_ATTACK`: the kind of a weapon repeats every ten attacks, and guns begin after all others.
    private static let attacksPerInput = 10, knife = 0, firstGun = 32

    var healthQ12: Int
    /// What has hit it since the last picture.
    private var blows = [EnemyDamage]()

    var blood: BloodSource? { nil }
    var hitCue: CombatCue? { .padlock }
    var position: SIMD3<Float> { CombatSpace.world(Self.place) }
    var facing: Int { 0 }
    var body: BodyVolume {
        BodyVolume(
            center: position, bottom: position.y - Self.halfHeight, top: position.y + Self.halfHeight,
            radius: Self.reach, baseY: position.y)
    }
    var cylinder: ActorCylinder {
        ActorCylinder(point: point, bottom: body.bottom, top: body.top, radius: Self.thickness, inner: body)
    }
    var lowAimPriority: Bool { false }
    var hasDetectedPlayer: Bool { true }
    var isSilentOnRadio: Bool { true }
    var leaping: Bool { false }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: 0) }
    var figure: EnemyFigure? { nil }

    init(health: Int = Self.fullHealth) {
        healthQ12 = health
    }

    mutating func take(_ damage: EnemyDamage) { blows.append(damage) }

    /// The lock does nothing by itself. ``settle()`` counts the blows.
    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? { nil }

    /// Counts the blows. A knife does half its damage, and any gun is enough.
    mutating func settle() {
        for blow in blows {
            if blow.attack >= Self.firstGun {
                healthQ12 = -1
            } else {
                let isKnife = blow.attack % Self.attacksPerInput == Self.knife
                healthQ12 -= isKnife ? blow.amountQ12 >> 1 : blow.amountQ12
            }
        }
        blows = []
    }
}
