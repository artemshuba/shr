import Foundation
import SH1Assets

/// Controls 4 and 15 call Combat_AttackPerform from the incoming keys.
/// Both area and strike take the four-sample, stop-on-contact path.
struct ScratcherStrike {
    enum Kind: Int {
        case overhead = 44, ground

        var attack: MeleeSweep.Attack {
            switch self {
            case .overhead:
                .init(rawValue, 0...99, damage: 16, blood: 3, shock: 0, range: 409...1638, size: .zero)
            case .ground:
                .init(rawValue, 8...15, damage: 16, blood: 4, shock: 0, range: 1638...5324, size: [1638, 819, 0])
            }
        }
    }

    let kind: Kind
    let origin: SIMD3<Int>
    let aim: CombatAngles
    let offset: Int

    func contact(
        _ sweep: inout MeleeSweep, eye: SIMD3<Float>, player: BodyVolume,
        collision: TownCollision
    ) -> MeleeSweep.Impact? {
        sweep.strike(
            kind.attack, offset: offset, origin: origin, angles: aim,
            eye: eye, target: player, collision: collision)
    }
}

/// PAL SLT controlState. The two strike states own the whole attack,
/// including recovery. The animation key and timer distinguish its phases.
/// ``waiting`` is only used by rate and sound checks, since no step of a spawn leads to it.
enum ScratcherState: Int, Sendable {
    case overheadWait = 1
    case overheadIdle = 2
    case overheadChase = 3
    case overheadStrike = 4
    case groundPatrol = 5
    case groundIdle = 6
    case groundChase = 7
    case drop = 8
    case overheadRecoil = 9
    case groundRecoil = 10
    case fallBack = 11
    case collapse = 12
    case death = 13
    case triggeredEntry = 14
    case groundStrike = 15
    case waiting = 16

    var canCall: Bool {
        switch self {
        case .overheadWait, .overheadIdle, .overheadChase, .groundPatrol, .groundIdle, .groundChase, .waiting: true
        default: false
        }
    }
}

/// Movement and attack controls share the heading, speed and recovery timer.
/// Angles wrap once the controller has submitted its strike.
struct ScratcherControl: Sendable {
    var control: ScratcherState
    var clock: ScratcherPlayback
    var yaw: Int
    var speed = 0
    var timer = 0
    var locked = false

    typealias Target = EnemyBearing

    mutating func strike(
        from position: SIMD3<Int>, at player: SIMD3<Int>, delta: Int,
        random: inout CombatRandom
    ) -> ScratcherStrike? {
        let target = Target(player &- position, yaw: yaw)
        let key = clock.frame
        speed = 0
        if control == .overheadStrike {
            if (98...103).contains(key) {
                if abs(target.turn) > (delta >> 2) + 1 {
                    yaw += target.turn.signum() * (delta >> 1)
                }
                if target.distance > 819 { speed = 4096 }
            } else if (104...105).contains(key) && clock.active {
                // In the sewer the origin uses an absolute Y, independent
                // of both the hanging model's root and its animated claws.
                let origin = SIMD3(position.x, -5939, position.z)
                let pitch = CombatAngles.angle(target.distance, player.y - 4505 - origin.y)
                return ScratcherStrike(
                    kind: .overhead, origin: origin,
                    aim: CombatAngles(yaw: yaw, pitch: pitch), offset: key - 98)
            } else if clock.motion == .overheadIdle {
                if target.distance > 24576 && random.rand16(.decision) & 15 == 0 {
                    control = .overheadChase
                    timer = 0
                    locked = false
                    clock.link(.run)
                } else {
                    timer += delta
                    if timer > 12288 && random.rand16(.decision) & 7 == 0 {
                        timer = 0
                        control = .overheadIdle
                        locked = false
                    }
                }
            }
            return nil
        }

        // The approach gate tests the signed angle. The turn gate below
        // it tests absolute magnitude and snaps on the last small step.
        if (116...123).contains(key) && target.distance > 4096 && target.turn < 227 { speed = 4096 }
        if (116...128).contains(key) {
            if abs(target.turn) > (delta >> 4) + 1 {
                yaw += target.turn.signum() * (delta >> 3)
            } else {
                yaw = target.heading
            }
        }
        if clock.active && clock.motion == .groundIdle {
            if timer == 0 { locked = false }
            timer += delta
            if timer > 10240 || (timer > 3276 && random.rand16(.decision) & 31 == 0) {
                control = .groundChase
                clock.link(.walk)
            }
        } else {
            timer = 0
        }
        guard clock.active, (124...130).contains(key) else { return nil }
        return ScratcherStrike(
            kind: .ground, origin: position &- [0, 3276, 0],
            aim: CombatAngles(yaw: yaw, pitch: 1024), offset: key - 116)
    }
}
