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
                .init(rawValue, 8...15, damage: 16, blood: 4, shock: 0, range: 1638...5324, size: [1638,819,0])
            }
        }
    }

    let kind: Kind
    let origin: SIMD3<Int>
    let aim: CombatAngles
    let offset: Int

    func contact(_ sweep: inout MeleeSweep, eye: SIMD3<Float>, player: BodyVolume,
                 collision: TownCollision) -> MeleeSweep.Impact? {
        sweep.strike(kind.attack, offset: offset, origin: origin, angles: aim,
                     eye: eye, target: player, collision: collision)
    }
}

/// Movement and attack controls share the heading, speed and recovery timer.
/// Angles wrap once the controller has submitted its strike.
struct ScratcherControl: Sendable {
    var control: Int
    var clock: ScratcherPlayback
    var yaw: Int
    var speed = 0
    var timer = 0
    var locked = false

    struct Target {
        let distance, heading, turn: Int

        init(_ difference: SIMD3<Int>, yaw: Int) {
            let x = difference.x >> 6, z = difference.z >> 6
            distance = Int(sqrt(Double(x*x + z*z))) << 6
            heading = CombatAngles.angle(difference.x, difference.z)
            turn = GroanerMovement.signed(heading - yaw)
        }
    }

    mutating func strike(from position: SIMD3<Int>, at player: SIMD3<Int>, delta: Int,
                         random: inout CombatRandom) -> ScratcherStrike? {
        let target = Target(player &- position, yaw: yaw)
        let key = clock.frame
        speed = 0
        if control == 4 {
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
                return ScratcherStrike(kind: .overhead, origin: origin,
                                       aim: CombatAngles(yaw: yaw, pitch: pitch), offset: key - 98)
            } else if clock.motion == .overheadIdle {
                if target.distance > 24576 && random.rand16(.decision) & 15 == 0 {
                    control = 3
                    timer = 0
                    locked = false
                    clock.link(.run)
                } else {
                    timer += delta
                    if timer > 12288 && random.rand16(.decision) & 7 == 0 {
                        timer = 0
                        control = 2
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
                control = 7
                clock.link(.walk)
            }
        } else {
            timer = 0
        }
        guard clock.active, (124...130).contains(key) else { return nil }
        return ScratcherStrike(kind: .ground, origin: position &- [0,3276,0],
                               aim: CombatAngles(yaw: yaw, pitch: 1024), offset: key - 116)
    }
}
