import SH1Assets

/// func_800DA9C8, the second phase. Cybil has no pistol, runs after Harry over the turning floor, hits him and
/// strangles him.
extension MonsterCybilControl {
    /// She comes back from out of sight after so many frames, and attacks again after so many.
    private static let hiddenFrames = 60, restFrames = 30
    /// Behind a horse for 3 s she gives up the straight way. It has to be within 6 m, and Harry within 2 m.
    private static let stuckTime = 12288, horseReach = 24576, stuckReach = 8192
    /// A walk without a blend starts at key 3.
    private static let walkStart = 12288
    /// She steps forward with 0.7 m/s from the 11th key of the reach on.
    private static let reachStep = 10, reachSpeed = 2867
    /// Five of eight times she grabs him.
    private static let choices = 8, grabs = 5
    /// She stays 0.62 m in front of him or 0.8 m behind him, and gets there by 1/128 m a frame.
    private static let frontGap = 2539, backGap = 3276, nudge = 32
    /// The hold costs four points of health a second.
    private static let drainRate = 4
    /// After it she is a tenth of a metre further, 33.75° to the right.
    private static let stepAside = 409, stepAngle = 384
    static let handBlow = MeleeSweep.Attack(
        65, 11...14, damage: 25, blood: 0, shock: 1024, range: 0...2048, size: .zero)
    static let grab = MeleeSweep.Attack(
        66, 0...99, damage: 1, blood: 0, shock: 0, range: 0...1638, size: [1638, 1638, 1638])

    mutating func fightWithHands(_ view: MonsterCybilView, grip: SIMD3<Int>, random: inout CombatRandom) {
        moveLegsWithHands(view, random: &random)
        moveTorsoWithHands(view, grip: grip, random: &random)
    }

    // MARK: - Legs

    private mutating func moveLegsWithHands(_ view: MonsterCybilView, random: inout CombatRandom) {
        switch lower.act {
        case .walk:
            lower.begin(.walk, time: Self.walkStart)
            chaseWithHands(view, random: &random)
        case .reach:
            lower.begin()
            face(view.harry.position)
            if lower.key >= assets.tracks[.reach].keys.lowerBound + Self.reachStep { speed = Self.reachSpeed }
        case .strangle:
            lower.begin()
            if lower.playback.active { lower.playback.seek(gripTime) }
            speed = 0
            closeIn(view)
        case .letGo:
            lower.begin()
            if lower.key == assets.tracks[.letGo].keys.upperBound {
                lower.turn(to: .walk)
                position.x += (CombatAngles.sine(yaw + Self.stepAngle) * Self.stepAside) >> 12
                position.z += (CombatAngles.sine(yaw + Self.stepAngle + 1024) * Self.stepAside) >> 12
            }
        case .strike:
            speed = 0
            lower.begin()
        case .flinch: flinchLegs()
        case .aim, .shoot, .lower, .dismount, .ride: break
        }
    }

    private mutating func chaseWithHands(_ view: MonsterCybilView, random: inout CombatRandom) {
        avoidWalls(view, random: &random)
        if !view.harry.isDead && detour == .none {
            if distance > Self.tooNear { face(view.harry.position) }
            stride()
            if !isSeen {
                speed <<= 1
                if count > Self.hiddenFrames {
                    count = 0
                    reappear(view)
                }
            }
            detourTime = isBehindHorse ? detourTime + view.step.control : 0
            if detourTime > Self.stuckTime {
                detour = .strolls
                detourTime = 0
            }
        } else if detour == .strolls {
            stroll(view, random: &random)
        } else {
            stride()
        }
        way = 0
    }

    /// func_800DBD64. A horse is closer to her than Harry.
    private var isBehindHorse: Bool {
        guard distance <= Self.stuckReach else { return false }

        let place = position &- SIMD3(MerryGoRound.center.x, 0, MerryGoRound.center.y)
        let nearest = assets.horses.map { Self.length(SIMD3($0.place.x, 0, $0.place.y) &- place) }.min() ?? .max
        return min(nearest, Self.horseReach) < distance
    }

    private mutating func closeIn(_ view: MonsterCybilView) {
        guard let side = view.harry.grip?.side else { return }

        let gap = side == .front ? Self.frontGap : Self.backGap, angle = yaw + 2048
        let spot = view.harry.position
        let x = spot.x + (CombatAngles.sine(angle) * gap) >> 12
        let z = spot.z + (CombatAngles.sine(angle + 1024) * gap) >> 12
        position.x += (x - position.x).signum() * Self.nudge
        position.z += (z - position.z).signum() * Self.nudge
    }

    // MARK: - Upper half

    private mutating func moveTorsoWithHands(
        _ view: MonsterCybilView, grip: SIMD3<Int>, random: inout CombatRandom
    ) {
        switch upper.act {
        case .walk:
            upper.begin(.walk, time: Self.walkStart)
            followLegs()
            guard !view.harry.isDead, detour == .none, distance < Self.near, count > Self.restFrames else { return }

            turn(to: random.rand16(.decision) % Self.choices >= Self.grabs ? .strike : .reach)
        case .reach:
            hand = grip
            upper.begin()
            guard upper.key == assets.tracks[.reach].keys.upperBound else { return }

            turn(to: strike(Self.grab, view, random: &random) ? .strangle : .letGo)
            speed = 0
            time = 0
        case .strangle: strangle(view)
        case .letGo:
            upper.begin()
            guard upper.key == assets.tracks[.letGo].keys.upperBound else { return }

            upper.turn(to: .walk)
            count = 0
            detour = .strolls
        case .strike:
            strikeOut(Self.handBlow, view, grip: grip, random: &random)
            if upper.key == Self.strikeEnd {
                turn(to: .walk)
                hasSounded = false
            }
        case .flinch: flinchTorso()
        case .ride: upper.begin()
        case .aim, .shoot, .lower, .dismount: break
        }
    }

    private mutating func strangle(_ view: MonsterCybilView) {
        upper.begin()
        if upper.playback.active { upper.playback.seek(gripTime) }
        if isHarryStruck && !view.harry.isDead {
            events.append(.drain(view.step.control * Self.drainRate))
        } else {
            turn(to: .letGo)
        }
        guard upper.playback.active else { return }

        let index = upper.key - assets.tracks[.strangle].keys.lowerBound
        guard assets.leans.indices.contains(index + 1) else {
            lean = 0
            return
        }

        let start = assets.leans[index], change = assets.leans[index + 1] - start
        lean = start + change * (upper.playback.time & 4095) / 4096
    }
}
