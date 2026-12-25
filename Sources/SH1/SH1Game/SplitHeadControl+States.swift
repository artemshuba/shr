import SH1Assets

extension SplitHeadControl {
    /// A right angle of 4096 a turn, and what it takes for a strike with the closed head.
    private static let rightAngle = 1024, buttAngle = 256
    /// 60, 30 and 15 degrees.
    private static let wide = 682, narrow = 341, straight = 170
    /// 7.5 degrees
    private static let exact = 85
    /// One of sixteen looks around turns this far from the last, with this much chance to both sides.
    private static let lookStep = 256, lookChance = 64
    private static let looks = 16

    // MARK: - Attacks

    /// SplitHead_Control_1
    mutating func approachToBite(_ scene: Scene, random: inout CombatRandom) {
        switch playback.motion {
        case .walk where playback.active: walkToBite(scene)
        case .stagger: accelerate(19660, to: 0, scene)
        case .stand: standAfterBite(scene, random: &random)
        case _ where hasHarry:
            if playback.motion == .bite && playback.active { playback.link(.swallow) }
            accelerate(4915, to: 0, scene)
            turnToHarry(.slow, scene)
            if playback.frame == 35 && scene.poll { cries.append(.chew) }
        default:
            accelerate(4915, to: scene.harry.distance < 11468 ? 0 : 2457, scene)
            turnToHarry(.slow, scene)
        }
    }

    private mutating func walkToBite(_ scene: Scene) {
        let harry = scene.harry
        if harry.distance > 14336 {
            accelerate(9830, to: 9830, scene)
        } else if abs(harry.turn) > Self.rightAngle {
            state = .stalk
        } else {
            endsStride = true
            accelerate(19660, to: 0, scene)
            if completesStride {
                playback.link(.bite)
                cries.append(.cue(.splitBite))
            }
        }

        turnToHarry(.quick, scene)
    }

    /// A hit in the jaws makes it reel, or step back one time in four.
    private mutating func standAfterBite(_ scene: Scene, random: inout CombatRandom) {
        accelerate(19660, to: 0, scene)
        if isShaken {
            isShaken = false
            if random.rand16(.decision) & 3 == 0 {
                state = .retreat
                playback.link(.retreat)
            } else {
                playback.link(.stagger)
            }
        } else if playback.active && scene.poll && random.rand16(.decision) & 31 == 0 {
            playback.link(.walk)
            state = .stalk
        }
    }

    /// SplitHead_Control_3
    mutating func approachToButt(_ scene: Scene, random: inout CombatRandom) {
        switch playback.motion {
        case .walk where playback.active: walkToButt(scene)
        case .stand:
            accelerate(6552, to: 0, scene)
            restTimer += scene.delta
            guard playback.active, scene.poll else { return }

            // It draws even when the time is up.
            let isRested = random.rand16(.decision) & 63 == 0
            guard isRested || restTimer > 16384 else { return }

            restTimer = 0
            playback.link(.walk)
            state = .prowl
        default:
            accelerate(16384, to: scene.harry.distance < 26214 ? 0 : 9830, scene)
            turnToHarry(.slow, scene)
        }
    }

    private mutating func walkToButt(_ scene: Scene) {
        let harry = scene.harry
        if harry.distance > 16384 {
            accelerate(16384, to: 9830, scene)
        } else if abs(harry.turn) > Self.rightAngle || harry.distance < 13107 && abs(harry.turn) > Self.buttAngle {
            state = .prowl
        } else {
            endsStride = true
            accelerate(65536, to: 0, scene)
            if completesStride {
                playback.link(.headbutt)
                cries.append(.cue(.splitHeadbutt))
            }
        }

        turnToHarry(.steady, scene)
    }

    // MARK: - Prowling

    /// SplitHead_Control_2
    mutating func prowl(_ scene: Scene, random: inout CombatRandom) {
        let off = roam(.closed, scene, random: &random), distance = scene.harry.distance
        if distance < 26214 && (off < Self.exact || distance > 13107 && off < Self.straight) && seesHarry(scene) {
            state = .headbutt
        }

        wantVoice(scene, random: &random)
    }

    /// SplitHead_Control_5
    mutating func stalk(_ scene: Scene, random: inout CombatRandom) {
        let off = roam(.open, scene, random: &random), distance = scene.harry.distance
        if distance > 11673 && distance < 16384 && off < Self.straight && seesHarry(scene) {
            state = .bite
            if random.rand16(.voice) & 7 == 0 { wantsCall = true }
        }

        wantVoice(scene, random: &random)
    }

    private func seesHarry(_ scene: Scene) -> Bool { scene.isClear(scene.harry.heading, scene.harry.distance) }

    private mutating func wantVoice(_ scene: Scene, random: inout CombatRandom) {
        guard scene.poll else { return }

        if random.rand16(.voice) & 127 == 0 { wantsCall = true }
        if random.rand16(.voice) & 63 == 0 { wantsGrunt = true }
    }

    /// Turns to the way that it has chosen and walks it. Returns how far it looks away from Harry then.
    private mutating func roam(_ roam: SplitHeadRoam, _ scene: Scene, random: inout CombatRandom) -> Int {
        if lookTimer > roam.patience && scene.poll { lookAround(roam, scene, random: &random) }
        lookTimer += scene.delta
        turn(to: way, by: GroanerMovement.signed(way - yaw), pace: roam.pace, scene)

        let off = abs(GroanerMovement.signed(way - yaw))
        let offHarry = abs(GroanerMovement.signed(scene.harry.heading - yaw))
        let isNear = scene.harry.distance <= roam.near
        let goal: Int
        if abs(off - offHarry) < Self.straight {
            if isNear && offHarry > roam.leastTurn && off < Self.wide {
                goal = roam.backward
            } else {
                goal = off > (isNear ? Self.wide : Self.rightAngle) ? 0 : roam.forward
            }
        } else {
            goal = off < Self.narrow ? roam.forward : 0
        }
        accelerate(roam.acceleration, to: goal, scene)
        return offHarry
    }

    /// Looks for a free way, first at Harry and then further and further to his sides.
    private mutating func lookAround(_ roam: SplitHeadRoam, _ scene: Scene, random: inout CombatRandom) {
        let distance = scene.harry.distance, side = looksLeft ? 1 : -1
        looksLeft.toggle()
        var angle = 0
        for look in 0..<Self.looks {
            var sway = 0
            if look != 0 && look != Self.looks - 1 {
                sway = random.rand16(.steering) % (2 * Self.lookChance) - Self.lookChance
                sway *= look.isMultiple(of: 2) ? -side : side
            }
            let beside =
                angle < Self.rightAngle
                ? roam.reach
                : (distance * CombatAngles.sine(angle + 1024) + CombatAngles.sine(angle) * roam.reach) >> 12
            let heading = scene.harry.heading + angle + sway
            if scene.isClear(heading, max(beside, distance)) {
                way = heading
                lookTimer = 0
                return
            }

            if look.isMultiple(of: 2) { angle += Self.lookStep }
        }
    }

    // MARK: - Roar, retreat and death

    /// SplitHead_Control_4
    mutating func roar(_ scene: Scene) {
        accelerate(6552, to: 0, scene)
        switch playback.motion {
        case .walk:
            endsStride = true
            if completesStride { beginRoar(scene) }
        case .stand where playback.active: beginRoar(scene)
        case .roar:
            guard growRoar(scene) else { return }

            state = .stalk
            playback.link(.walk)
            cries.append(.hush)
        case .bite, .headbutt, .stagger, .die, .dieOpen, .retreat, .stand, .lie, .lieOpen, .swallow: break
        }
    }

    private mutating func beginRoar(_ scene: Scene) {
        playback.link(.roar)
        cries.append(.roar(volume: 128))
    }

    /// SplitHead_Control_7
    mutating func retreat(_ scene: Scene) {
        guard playback.motion == .retreat else {
            state = .roar
            return
        }

        accelerate(3276, to: -4915, scene)
        turnToHarry(.steady, scene)
    }

    /// The hit that takes the last of its health. A bite ends with the head open.
    mutating func beginDeath() {
        if playback.motion == .bite {
            playback.link(.dieOpen)
        } else if speed != 0 {
            stridesForward = speed > 0
        }
        state = .die
    }

    /// SplitHead_Control_6
    mutating func die(_ scene: Scene) {
        switch playback.motion {
        case .walk where playback.active:
            accelerate(2048, to: 0, scene)
            if completesStride { fallDown(scene) }
        case .walk, .roar, .stand: fallDown(scene)
        case .die, .dieOpen, .lie, .lieOpen:
            accelerate(4096, to: 0, scene)
            guard !hasCried else { return }

            hasCried = true
            cries.append(.cue(.splitDeath))
        case .bite, .headbutt, .stagger, .retreat, .swallow: break
        }
    }

    private mutating func fallDown(_ scene: Scene) {
        playback.link(.die)
        accelerate(4096, to: 0, scene)
    }
}
