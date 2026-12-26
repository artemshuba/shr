import SH1Assets
import SHCore

extension HangedScratcher {
    /// Q12 metres to Harry at which a waiting one looks for him.
    private static let nearby = 4096
    /// Q12 metres around one on the floor. It also looks for Harry while the camera sees this box.
    private static let screenBox = (low: SIMD3(-2048, -4096, -2048), high: SIMD3(2048, 0, 2048))

    /// The controls in which it goes where it wants. No spawn leads to ``ScratcherState/waiting``.
    mutating func navigate(
        player: Vector, trace: PursuitTrace, blocked: Bool, canAttack: Bool,
        exit: Bool, senses: ScratcherSenses = ScratcherSenses(), delta: Int, random: inout CombatRandom
    ) {
        let prey = Prey(player &- positionQ12, yaw: yaw)
        switch control {
        case .overheadWait:
            if prey.distance < Self.nearby, sees(player, prey, trace: trace, senses: senses, isOverhead: true) {
                state.control = .overheadChase
                state.clock.link(.run)
            }
        case .groundPatrol:
            if prey.distance < Self.nearby || isOnScreen(senses.camera),
                sees(player, prey, trace: trace, senses: senses, isOverhead: false)
            {
                state.control = .groundChase
                state.clock.link(.walk)
            }
        case .overheadIdle: waitOverhead(prey, delta: delta, random: &random)
        case .overheadChase:
            turnOverhead(prey, trace: trace, delta: delta, random: &random)
            attackOverhead(prey, canAttack: canAttack, exit: exit, random: &random)
        case .groundIdle: waitOnGround(prey, delta: delta, random: &random)
        case .groundChase:
            guard prey.distance <= 65536 else {
                loseTrack()
                return
            }

            turnOnGround(prey, trace: trace, blocked: blocked, delta: delta, random: &random)
            // The floor attack reads the post-turn angle. The ceiling
            // attack uses the angle from the start of the tick.
            if !blocked && canAttack && prey.distance < 4915
                && abs(GroanerMovement.signed(prey.heading - yaw)) < 227
            {
                requestStrike(overhead: false)
            }
        default: break
        }
    }

    private func isOnScreen(_ camera: CameraPose?) -> Bool {
        guard let camera else { return false }

        return ScreenBox(positionQ12 &+ Self.screenBox.low, positionQ12 &+ Self.screenBox.high).isVisible(from: camera)
    }

    private func sees(
        _ player: Vector, _ prey: Prey, trace: PursuitTrace, senses: ScratcherSenses, isOverhead: Bool
    ) -> Bool {
        guard let sight = senses.sight(isOverhead: isOverhead), !trace.wallToPlayer(prey.offset),
            sight.covers(distance: prey.distance, turn: prey.turn)
        else { return false }

        return !trace.sightBlocked(
            to: CombatSpace.world(player), eyeHeight: hull.shape.aim, light: senses.light)
    }

    private mutating func waitOverhead(_ prey: Prey, delta: Int, random: inout CombatRandom) {
        approach(0, by: delta * 4)
        if prey.distance < 20480 || (prey.distance < 81920 && random.rand16(.decision) == 0) {
            state.control = .overheadChase
            state.clock.link(.run)
        }
    }

    private mutating func turnOverhead(_ prey: Prey, trace: PursuitTrace, delta: Int, random: inout CombatRandom) {
        let threshold = (delta >> 2) + 1
        guard prey.turn >= threshold else {
            approach(runLimit, by: delta * 4)
            state.timer = 0
            return
        }

        let speed =
            prey.turn < 682 && prey.distance > 8192
            ? runLimit
            : (prey.turn < 1365 && prey.distance > 16384 ? runLimit / 2 : 0)
        approach(speed, by: delta * 4)

        state.timer += delta
        let probe =
            prey.distance > 30720 && state.timer > 7372
            ? 20480
            : (prey.distance > 12288 && state.timer > 2457 ? 6144 : 0)
        if probe > 0 {
            targetHeading = trace.heading(to: prey.offset, distance: probe, approach: true, random: &random) ?? yaw
        } else {
            targetHeading = prey.heading
        }
        state.timer = 0

        let difference = GroanerMovement.signed(targetHeading - yaw)
        if abs(difference) > threshold { state.yaw += difference.signum() * (delta >> 1) }
    }

    private mutating func attackOverhead(_ prey: Prey, canAttack: Bool, exit: Bool, random: inout CombatRandom) {
        if exit {
            state.control = .drop
            state.clock.link(.drop)
            state.speed = 0
            drop = true
        } else if canAttack && prey.distance < 4096 && prey.turn < 341 && prey.height > 14336 && prey.height < 15155 {
            requestStrike(overhead: true)
        } else if prey.distance > 81920 && random.rand16(.decision) & 31 == 0 {
            state.control = .overheadIdle
            state.clock.link(.overheadIdle)
        }
    }

    private mutating func waitOnGround(_ prey: Prey, delta: Int, random: inout CombatRandom) {
        approach(0, by: delta * 4)
        if state.timer == 0 && clock.active && clock.motion == .groundIdle {
            if (prey.distance < 49152 && random.rand16(.decision) & 127 == 0)
                || (prey.distance < 24576 && random.rand16(.decision) & 15 == 0)
            {
                state.control = .groundChase
                state.clock.link(.walk)
            }
        }

        state.timer = max(0, state.timer - delta)
    }

    private mutating func loseTrack() {
        state.control = .groundIdle
        state.timer = 2048
        state.clock.link(.groundIdle)
        hull.previous = 37
    }

    private mutating func turnOnGround(
        _ prey: Prey, trace: PursuitTrace, blocked: Bool, delta: Int, random: inout CombatRandom
    ) {
        let threshold = (delta >> 3) + 1
        guard prey.turn >= threshold || blocked else {
            approach(walkLimit, by: delta * 2)
            state.timer = 0
            return
        }

        if blocked || (prey.turn < 512 && prey.distance > 8192) {
            approach(walkLimit, by: delta * 2)
        } else if prey.turn < 1024 && prey.distance > 16384 {
            approach(walkLimit / 2, by: delta * 2)
        } else {
            approach(0, by: delta * 4)
        }

        state.timer += delta
        if prey.distance < 8192 && !blocked {
            state.timer = 0
            targetHeading = prey.heading
        } else if state.timer > 2457 || (state.timer > 1228 && blocked && random.rand16(.decision) & 7 == 0) {
            state.timer = 0
            targetHeading =
                trace.heading(to: prey.offset, distance: 4096, approach: true, random: &random) ?? yaw - 2048
        }

        let difference = GroanerMovement.signed(targetHeading - yaw)
        state.yaw = abs(difference) > threshold ? yaw + difference.signum() * (delta >> 2) : targetHeading
    }

    private mutating func requestStrike(overhead: Bool) {
        state.control = overhead ? .overheadStrike : .groundStrike
        state.timer = 0
        state.locked = true
        state.clock.link(overhead ? .overheadStrike : .groundStrike)
        sweep = MeleeSweep()
    }
}

extension HangedScratcher {
    /// Harry as seen at the start of the tick, before the actor turns.
    private struct Prey {
        let distance, turn, heading, height: Int
        let offset: SIMD2<Float>

        init(_ difference: Vector, yaw: Int) {
            let bearing = ScratcherControl.Target(difference, yaw: yaw)
            distance = bearing.distance
            turn = abs(bearing.turn)
            heading = bearing.heading
            height = difference.y
            offset = SIMD2(Float(difference.x), -Float(difference.z)) / 4096
        }
    }
}
