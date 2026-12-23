import SH1Assets

extension HangedScratcher {
    /// sharedFunc_800D3214_5_s00 tests sewer coordinates. Combat Test
    /// runs on the crash street, so its suspended route has no sewer exits.
    static func ceilingExit(at p: Vector, material: Int) -> Bool {
        guard material != 7 else { return false }
        if p.x > -40 * 4096 { return p.z > -9 * 4096 }
        if p.x > -80 * 4096 {
            return (-62 * 4096 ... -57 * 4096).contains(p.x) && (p.z > -10 * 4096 || p.z < -14 * 4096)
        }
        return p.z <= -89 * 4096 && p.x >= -89 * 4096
    }

    /// Steps 3 and 6 start in controls 2 and 6. Controls 1, 5, 14 and
    /// 16 depend on other event entrances and are unreachable here.
    mutating func navigate(
        player: Vector, trace: PursuitTrace, blocked: Bool, canAttack: Bool,
        exit: Bool, delta: Int, random: inout CombatRandom
    ) {
        let difference = player &- positionQ12
        let target = ScratcherControl.Target(difference, yaw: yaw)
        let distance = target.distance
        let turn = abs(target.turn)
        let offset = SIMD2<Float>(Float(difference.x), -Float(difference.z)) / 4096
        switch control {
        case .overheadIdle:
            approach(0, by: delta * 4)
            if distance < 20480 || (distance < 81920 && random.rand16(.decision) == 0) {
                state.control = .overheadChase
                state.clock.link(.run)
            }
        case .overheadChase:
            let threshold = (delta >> 2) + 1
            if turn < threshold {
                approach(runLimit, by: delta * 4)
                state.timer = 0
            } else {
                let speed =
                    turn < 682 && distance > 8192
                    ? runLimit
                    : (turn < 1365 && distance > 16384 ? runLimit / 2 : 0)
                approach(speed, by: delta * 4)
                state.timer += delta
                let probe =
                    distance > 30720 && state.timer > 7372
                    ? 20480
                    : (distance > 12288 && state.timer > 2457 ? 6144 : 0)
                if probe > 0 {
                    targetHeading = trace.heading(to: offset, distance: probe, approach: true, random: &random) ?? yaw
                } else {
                    targetHeading = target.heading
                }
                state.timer = 0
                let difference = GroanerMovement.signed(targetHeading - yaw)
                if abs(difference) > threshold { state.yaw += difference.signum() * (delta >> 1) }
            }
            if exit {
                state.control = .drop
                state.clock.link(.drop)
                state.speed = 0
                drop = true
            } else if canAttack && distance < 4096 && turn < 341 && difference.y > 14336 && difference.y < 15155 {
                requestStrike(overhead: true)
            } else if distance > 81920 && random.rand16(.decision) & 31 == 0 {
                state.control = .overheadIdle
                state.clock.link(.overheadIdle)
            }
        case .groundIdle:
            approach(0, by: delta * 4)
            if state.timer == 0 && clock.active && clock.motion == .groundIdle {
                if (distance < 49152 && random.rand16(.decision) & 127 == 0)
                    || (distance < 24576 && random.rand16(.decision) & 15 == 0)
                {
                    state.control = .groundChase
                    state.clock.link(.walk)
                }
            }
            state.timer = max(0, state.timer - delta)
        case .groundChase:
            if distance > 65536 {
                state.control = .groundIdle
                state.timer = 2048
                state.clock.link(.groundIdle)
                hull.previous = 37
                return
            }
            let threshold = (delta >> 3) + 1
            if turn < threshold && !blocked {
                approach(walkLimit, by: delta * 2)
                state.timer = 0
            } else {
                if blocked || (turn < 512 && distance > 8192) {
                    approach(walkLimit, by: delta * 2)
                } else if turn < 1024 && distance > 16384 {
                    approach(walkLimit / 2, by: delta * 2)
                } else {
                    approach(0, by: delta * 4)
                }
                state.timer += delta
                if distance < 8192 && !blocked {
                    state.timer = 0
                    targetHeading = target.heading
                } else if state.timer > 2457 || (state.timer > 1228 && blocked && random.rand16(.decision) & 7 == 0) {
                    state.timer = 0
                    targetHeading =
                        trace.heading(to: offset, distance: 4096, approach: true, random: &random) ?? yaw - 2048
                }
                let difference = GroanerMovement.signed(targetHeading - yaw)
                state.yaw = abs(difference) > threshold ? yaw + difference.signum() * (delta >> 2) : targetHeading
            }
            // The floor attack reads the post-turn angle. The ceiling
            // attack above uses the angle from the start of the tick.
            if !blocked && canAttack && distance < 4915 && abs(GroanerMovement.signed(target.heading - yaw)) < 227 {
                requestStrike(overhead: false)
            }
        default: break
        }
    }

    private mutating func requestStrike(overhead: Bool) {
        state.control = overhead ? .overheadStrike : .groundStrike
        state.timer = 0
        state.locked = true
        state.clock.link(overhead ? .overheadStrike : .groundStrike)
        sweep = MeleeSweep()
    }
}
