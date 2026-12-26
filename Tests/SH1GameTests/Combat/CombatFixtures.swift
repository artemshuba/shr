import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

extension CombatScene {
    var dogs: [Groaner] { enemies.compactMap { $0 as? Groaner } }
    var bird: AirScreamer? { enemies.first as? AirScreamer }

    // Shorthands for the state that checkpoints compare.
    var rules: CombatRules { arms.rules }
    var phase: WeaponPhase { arms.phase }
    var track: WeaponTrack? { arms.track }
    var upper: PoseSample { arms.upper }
    var target: Int? { arms.aim.target }
    var aimTime: Int { arms.aim.time }
    var flex: PlayerFlex { arms.aim.flex }
    var gas: GasWeapon { arms.gas }
    var gasAttack: MeleeSweep.Attack? { arms.gasAttack }
    var noise: UInt8 { field.noise }
    var random: CombatRandom { field.random }
    var hp: Int { injury.hp }
    var ammunition: CombatAmmunition {
        get { arms.ammunition }
        set { arms.ammunition = newValue }
    }
    var aimRules: AimRules {
        get { arms.rules.aim }
        set { arms.rules.aim = newValue }
    }

    // Extract individual cues from the ordered per-display buffer.
    var sound: CombatSound.Sample? {
        sounds.last {
            switch $0.sample {
            case .attack, .reload, .empty: true
            default: false
            }
        }?.sample
    }
    var impact: Weapon? {
        for event in sounds {
            if case .impact(let weapon) = event.sample { return weapon }
        }
        return nil
    }
    var spatial: [(cue: CombatCue, volume: Float, fine: Int)] {
        sounds.compactMap {
            guard case .cue(let cue) = $0.sample else { return nil }
            return (cue, Float($0.gain) / 256, $0.mix.fine)
        }
    }
}

struct NativeSteps {
    var clock = EventClock(hz: 120)
    var combat = CombatClock()
    mutating func next() -> CombatStep { combat.next(raw: clock.tick()) }
}

/// A flat arena with deterministic anchors and fixed initial actor spacing.
struct RangeFixture {
    var time = NativeSteps()
    let collision: TownCollision
    var player: TownPlayer
    var scene: CombatScene

    init(
        distance: Float, blocked: Bool = false, health: Int = 210, second: SIMD2<Float> = [-25, -143],
        lateralRecoil: Float = 0, barriers: [StreetBarrier] = [], random: CombatRandom = CombatRandom(),
        street: TownCollision? = nil
    ) {
        let wall = StreetBarrier(start: [-10, -148], end: [-3, -148], radius: 0.1, height: 2)
        collision =
            street
            ?? TownCollision(
                map: MapScene(
                    opening: nil, media: nil, cheryl: nil, cameraZones: [],
                    barriers: blocked ? [wall] : barriers, foliage: nil, location: .opening,
                    batches: [], instances: 0))
        let rig = Self.rig(lateralRecoil: lateralRecoil)
        scene = CombatScene(
            collision: collision, rig: rig, spawns: [[-5.5, -146], second],
            stats: GroanerStats(healthQ12: health * 4096, speedQ12: 4096), random: random)
        player = TownPlayer(collision: collision)
        player.place(at: scene.dogs[0].point - [0, distance], facing: .pi, collision: collision)
    }

    static func rig(lateralRecoil: Float = 0) -> CombatRig {
        CombatRig(
            body: { dog in
                BodyVolume(center: [dog.position.x, 0.6, dog.position.z], bottom: 0.3, top: 0.8, radius: 0.25)
            },
            foot: { player, _ in
                MeleeLine(hand: player.position + [0, 0.4, 0.4], direction: [0, 0, 1])
            },
            grip: { player, _, pose, _, _, _ in
                let offset = pose?.frame == 594 && pose?.fraction == 0 ? lateralRecoil : 0
                let hand = player.position + [offset, 0.8, 0]
                return (hand, hand + [0, -0.2, 0.75])
            })
    }

    mutating func tap(_ key: CombatKey) {
        scene.key(key, down: true)
        scene.key(key, down: false)
    }

    mutating func advance(_ ticks: Int, controls: Set<Control> = [], running: Bool = false) {
        for _ in 0..<ticks {
            scene.clearSounds()
            scene.tick(time.next(), player: &player, controls: controls, running: running, collision: collision)
        }
    }
}

func aimBody(_ point: SIMD3<Float>) -> BodyVolume {
    BodyVolume(center: point, bottom: point.y - 0.1, top: point.y + 0.1, radius: 0.1)
}

// A 4x1 transparent indexed TIM makes synthetic collision fixtures
// independent of the player's disc. The map only reads the batch label.
func combatStreet(
    curb: Float = 0, walls: [StreetBarrier] = [], around middle: SIMD2<Float> = .zero
) throws -> TownCollision {
    let header = Data([16, 0, 0, 0, 8, 0, 0, 0])
    let palette = Data([44, 0, 0, 0, 0, 0, 0, 0, 16, 0, 1, 0]) + Data(count: 16 * 2)
    let pixels = Data([14, 0, 0, 0, 0, 0, 0, 0, 1, 0, 1, 0, 0, 0])
    let tim = header + palette + pixels

    func panel(_ z: Float, _ end: Float, _ y: Float) -> [MapScene.Corner] {
        let a = SIMD3<Float>(-16, y, z), b = SIMD3<Float>(16, y, z)
        let c = SIMD3<Float>(16, y, end), d = SIMD3<Float>(-16, y, end)
        return [a, b, c, a, c, d].map { .init(position: $0 + [middle.x, 0, middle.y], uv: .zero) }
    }
    let batch = MapScene.Batch(
        texture: "THR0001F", atlas: try Atlas(tim),
        corners: panel(16, -0.5, 0) + panel(-0.5, -16, curb))
    return TownCollision(
        map: MapScene(
            opening: nil, media: nil, cheryl: nil, cameraZones: [],
            barriers: walls, foliage: nil, location: .opening, batches: [batch], instances: 0))
}

// Input bits from the isolated player traces, in controller order.
func motorControls(_ mask: Int) -> Set<Control> {
    let buttons: [Control] = [.forward, .backward, .left, .right, .stepLeft, .stepRight]
    return Set(buttons.enumerated().compactMap { mask & (1 << $0.offset) != 0 ? $0.element : nil })
}
