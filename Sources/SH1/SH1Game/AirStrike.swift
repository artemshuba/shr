import SH1Assets

enum AirAttack: Int, CaseIterable, Sendable {
    case standBite = 40, hoverBite, scratch

    // air_screamer.c controls 12, 25 and 40 compare keyframeIdx directly.
    // This bound is in whole keys even though 8192 also represents 2 in Q12.
    private static let attackKeyLimit = 8192

    var control: Int {
        switch self {
        case .standBite: 12
        case .hoverBite: 25
        case .scratch: 40
        }
    }

    var approach: AirScreamerMotion {
        switch self {
        case .standBite: .standing
        case .hoverBite: .hover
        case .scratch: .glide
        }
    }

    var motion: AirScreamerMotion {
        switch self {
        case .standBite: .standBite
        case .hoverBite: .hoverBite
        case .scratch: .scratch
        }
    }

    // weapon_data.c, attack IDs 40–42. The terminal check is inclusive.
    var attack: MeleeSweep.Attack {
        if self == .scratch {
            return .init(
                rawValue, 10...18, damage: 10, blood: 3, shock: 0,
                range: 0...1228, size: [819, 1228, 819])
        }
        return .init(
            rawValue, 2...9, damage: self == .standBite ? 22 : 18, blood: 4, shock: 0,
            range: 0...1228, size: .zero)
    }

    struct Line {
        let start, end: SIMD3<Int>

        var aim: CombatAngles {
            // func_80080478 measures Q12 world points. Round down each
            // squared term before the PS1 root approximation.
            let v = end &- start
            let length = CombatRoot.q12(((v.x * v.x) >> 12) + ((v.z * v.z) >> 12))
            return CombatAngles(yaw: CombatAngles.angle(v.x, v.z), pitch: CombatAngles.angle(length, v.y))
        }
    }

    func line(_ pose: AirPose) -> Line {
        func point(_ i: Int) -> SIMD3<Int> {
            if self == .scratch {
                return (pose[AirScreamerPoint.claw8[i]] &+ pose[AirScreamerPoint.claw5[i]]) / 2
            }
            return pose[AirScreamerPoint.beak[i]]
        }
        return Line(start: point(0), end: point(1))
    }

    enum Exit { case stay, missed, connected }

    /// The controller samples the incoming pose. A hit is visible on the
    /// next tick, before the next Combat_AttackUpdate clears hitFlags.
    func prepare(_ clock: inout AirPlayback, step: inout Int, hit: Bool) -> Exit {
        let ready = clock.active && (clock.motion == approach || (self == .standBite && clock.motion == .walk))
        switch step {
        case 0, 1:
            step = 1
            if ready {
                step = 2
                clock.link(motion)
            }
        case 2:
            if clock.active && clock.motion == motion && clock.key < Self.attackKeyLimit { step = 3 }
        case 3:
            if ready { return .missed }
            if hit {
                step = 4
                return .connected
            }
        case 4:
            if ready { return .connected }
        default: break
        }
        return .stay
    }

    // Controls 12, 25 and 40 branch only after the damage check.
    func resume(_ result: Exit, mode: inout Int, random: inout CombatRandom) -> Int {
        if result == .stay { return control }
        if self == .scratch {
            if mode == 5 && result == .connected {
                mode = 1
                return 42
            }
            return 39
        }
        let follow = self == .standBite ? 11 : 24
        let retreat: Bool
        if mode == 3 {
            mode = 2
            retreat = result == .connected && random.randomQ12(.decision) < 2048
        } else {
            retreat = result == .connected || random.randomQ12(.decision) < 2048
        }
        return retreat ? follow : follow - 1
    }
}

struct AirStrike: Sendable {
    private var sweep = MeleeSweep()
    private(set) var hit = false
    var finished: Bool { sweep.finished }

    mutating func update(
        _ kind: AirAttack, clock: AirPlayback, pose: AirPose, eye: SIMD3<Float>,
        target: BodyVolume, collision: TownCollision
    ) -> MeleeSweep.Impact? {
        guard clock.active, clock.motion == kind.motion else { return nil }
        let offset = clock.key - kind.motion.track.keys.lowerBound
        let line = kind.line(pose)
        let contact = sweep.strike(
            kind.attack, offset: offset, origin: line.start, angles: line.aim,
            eye: eye, target: target, collision: collision)
        hit = contact != nil
        return contact
    }
}
