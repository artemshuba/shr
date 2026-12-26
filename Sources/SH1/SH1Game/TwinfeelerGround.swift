import SH1Assets

/// What the larva does to the floor: dust, scratches, holes and dirt. func_800D5DF4
///
/// It runs once per PAL frame, as the original does. The pictures change from frame to frame there, and the speeds are
/// too small for shorter steps.
package struct TwinfeelerGround: Sendable {
    /// Which hole the script of a slot makes, and D_800E0930, which belongs to the first slot. The scripts of the others
    /// work on it as well.
    private struct Script: Sendable {
        var origin = SIMD3<Int>.zero
        var timer = 0, stage = 0
    }

    private static let columnCount = 16, holeCount = 3, dirtCount = 2, scriptCount = 3
    /// How far ahead of the larva's origin the floor breaks, Q12 metres.
    private static let sinkingReach = 5120, risingReach = 5324, holeReach = 4710
    /// When the steps of the scripts come, Q12 seconds.
    private static let sinkingTimes = (more: 3276, puff: 4096, end: 6144)
    private static let risingTimes = (first: 1228, hole: 1433, puff: 3686, end: 5324)
    /// The bit of a draw that lets another puff go in the last step of a burrow.
    private static let latePuffMask = 0x80
    /// func_800D1AFC. Five slow puffs go apart, a fifth of a turn from one to the next.
    private static let ring = (count: 5, turn: 819, scatter: 256)
    /// Their speed aside and the least one down, Q8 metres a second, and how much that varies.
    private static let ringSpeed = 0x99, ringFall = 0x70, ringFallRange = 0x20
    /// Their life, the most that they wait and their strength at first. Q12
    private static let ringLife = 7782, ringDelay = 256, ringStrength = 1228
    /// func_800D1C48. One puff rises from a fifth of a metre under the floor, if none of these bits is set.
    private static let puffMask = 0x30, puffDepth = 819, puffSpeed = 0x99, puffRise = -0x4c

    package private(set) var columns = (0..<Self.columnCount).map { DustColumn(slot: $0) }
    package internal(set) var scratches = Array(repeating: GroundMark(.scratch), count: Self.columnCount)
    package internal(set) var holes = Array(repeating: GroundMark(.hole), count: Self.holeCount)
    package private(set) var dirt = Array(repeating: GroundMark(.dirt), count: Self.dirtCount)
    /// Which joints were under their heights in the last frame. At first the original takes all for buried.
    private var buried = [Bool]()
    private var ways = [TwinfeelerDig.Way?](repeating: nil, count: Self.scriptCount)
    private var script = Script()
    /// D_800E08F0, where the puffs come from.
    private var center = SIMD3<Int>.zero

    /// func_800D344C
    /// - Parameter floor: The height under the larva, native Q12.
    mutating func start(_ dig: TwinfeelerDig, floor: Int) {
        guard let slot = ways.firstIndex(where: { $0 == nil }) else { return }

        ways[slot] = dig.way
        // The original sets up the slot itself, and only the first one is ever read.
        if slot == 0 { script = Script(origin: [dig.point.x, floor, dig.point.z]) }
    }

    /// One PAL frame.
    /// - Parameters:
    ///   - joint: Where a joint of the larva is after its update, native Q12.
    ///   - yaw: Of the larva then.
    mutating func advance(
        _ delta: Int, joint: (Int) -> SIMD3<Int>, yaw: Int, isUnderground: Bool, assets: TwinfeelerAssets,
        random: inout CombatRandom
    ) {
        cross(joint, isUnderground: isUnderground, assets: assets)
        for slot in ways.indices {
            switch ways[slot] {
            case .down: sink(yaw: yaw, random: &random)
            case .up: rise(yaw: yaw, random: &random)
            case nil: continue
            }
            script.timer += delta
        }

        for index in columns.indices { columns[index].advance(delta, yaw: yaw, random: &random) }
        for index in scratches.indices { scratches[index].advance(delta) }
        for index in holes.indices { holes[index].advance(delta) }
        for index in dirt.indices { dirt[index].advance(delta) }
    }

    /// func_800D1900 with the drift 3: a puff that stays where it is.
    /// - Parameter place: Native Q12.
    mutating func raise(at place: SIMD3<Int>) {
        guard let slot = columns.firstIndex(where: \.isFree) else { return }

        columns[slot].start(at: place, drift: .free(.zero))
    }

    // MARK: - Legs

    /// func_800D5C3C
    private mutating func cross(_ joint: (Int) -> SIMD3<Int>, isUnderground: Bool, assets: TwinfeelerAssets) {
        if buried.isEmpty { buried = Array(repeating: true, count: assets.crossings.count) }
        for (index, crossing) in assets.crossings.enumerated() {
            let point = joint(crossing.joint), isBuried = crossing.height < point.y >> 4
            guard isBuried != buried[index] else { continue }

            buried[index] = isBuried
            // The two sides of a pair of legs.
            let slot = index / 4 + (index & 1), place = SIMD3(point.x, 0, point.z)
            if columns[slot].isFree {
                columns[slot].startOverLeg(at: place, drift: slot & 1 == 0 ? .right : .left)
            }
            if !assets.isSoft(SIMD2(point.x, point.z) &>> 4), !isUnderground, scratches[slot].isFree {
                scratches[slot].start(at: place)
            }
        }
    }

    // MARK: - Holes

    /// func_800D3114
    private mutating func sink(yaw: Int, random: inout CombatRandom) {
        switch script.stage {
        case 0:
            center = ahead(Self.sinkingReach, yaw: yaw)
            puffAround(random: &random)
            open(at: center)
            script.stage = 1
        case 1 where script.timer >= Self.sinkingTimes.more:
            puffAround(random: &random)
            script.stage = 2
        case 2 where script.timer >= Self.sinkingTimes.puff:
            puff(random: &random)
            script.stage = 3
        case 3:
            if script.timer >= Self.sinkingTimes.end {
                puffAround(random: &random)
                ways[0] = nil
            }
            if random.rand16(.dust) & Self.latePuffMask != 0 { puff(random: &random) }
        default: break
        }
    }

    /// func_800D326C
    private mutating func rise(yaw: Int, random: inout CombatRandom) {
        switch script.stage {
        case 0:
            center = ahead(Self.risingReach, yaw: yaw)
            script.stage = 1
        case 1:
            if script.timer >= Self.risingTimes.first { script.stage = 2 }
            puff(random: &random)
        case 2 where script.timer >= Self.risingTimes.hole:
            open(at: ahead(Self.holeReach, yaw: yaw))
            puffAround(random: &random)
            script.stage = 3
        case 3 where script.timer >= Self.risingTimes.puff:
            puff(random: &random)
            script.stage = 4
        case 4 where script.timer >= Self.risingTimes.end:
            puffAround(random: &random)
            ways[0] = nil
        default: break
        }
    }

    private func ahead(_ distance: Int, yaw: Int) -> SIMD3<Int> {
        let way = GroanerMovement.offset(distance, along: yaw)
        return script.origin &+ [way.x, 0, way.y]
    }

    /// func_800D26FC and func_800D2684
    private mutating func open(at place: SIMD3<Int>) {
        if let slot = holes.firstIndex(where: \.isFree) { holes[slot].start(at: place) }
        if let slot = dirt.firstIndex(where: \.isFree) { dirt[slot].start(at: place) }
    }

    /// func_800D1AFC
    private mutating func puffAround(random: inout CombatRandom) {
        var angle = random.rand16(.dust)
        for _ in 0..<Self.ring.count {
            if let slot = columns.firstIndex(where: \.isFree) {
                angle += random.rand16(.dust) % Self.ring.scatter - Self.ring.scatter / 2
                let way = GroanerMovement.offset(Self.ringSpeed, along: angle)
                let fall = Self.ringFall + random.rand16(.dust) % Self.ringFallRange
                columns[slot].startSlow(
                    at: center, velocity: [way.x, fall, way.y], life: Self.ringLife,
                    delay: random.rand16(.dust) % Self.ringDelay, strength: Self.ringStrength)
            }
            angle += Self.ring.turn
        }
    }

    /// func_800D1C48
    private mutating func puff(random: inout CombatRandom) {
        guard random.rand16(.dust) & Self.puffMask == 0, let slot = columns.firstIndex(where: \.isFree) else { return }

        func scatter() -> Int { random.rand16(.dust) % Self.puffSpeed - Self.puffSpeed / 2 }
        let x = scatter(), z = scatter()
        columns[slot].start(at: center &+ [0, Self.puffDepth, 0], drift: .free([x, Self.puffRise, z]))
    }
}
