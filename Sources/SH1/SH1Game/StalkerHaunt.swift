import SH1Assets

/// Stalker_Control_2, which only MAP0_S00 uses. It needs no senses: it always runs for the point where Harry is
/// expected, and nothing makes it give up.
extension StalkerControl {
    /// Q12 metres. Beyond the first it turns at once off the screen, within the second it turns several times.
    private static let far = 32768, close = 8192
    /// Too close for either attack, and the reach of a swipe and of a grab.
    private static let tooClose = 2867, swipeReach = 3686, grabReach = 2048...4096
    /// Length of a way around a wall, 2 m.
    private static let detour = 8192
    /// How long it follows that way at least, 2.5 s.
    private static let detourTime = 10240
    /// Q12 metres a second along a wall.
    private static let detourSpeed = 4096
    /// Q12 accelerations: 0.5 on foot, 1.5 to turn around.
    private static let gain = 2048, brake = 6144
    /// Angles in units of 1/4096 turn: 90 and 60 degrees.
    private static let quarter = 1024, sixth = 682

    /// `onScreen` answers whether the camera sees the Stalker. It is asked only when it matters.
    mutating func haunt(
        _ view: StalkerView, from p: Vector, probe: some PursuitProbe, random: inout CombatRandom,
        onScreen: () -> Bool, cry: (Cry, inout CombatRandom) -> Void
    ) {
        let goal = view.spot &+ view.lead
        let bearing = EnemyBearing([goal.x - p.x, 0, goal.y - p.z], yaw: yaw)
        if bearing.distance > Self.far && hostile && !onScreen() { snapping = true }

        let way = SIMD2(view.point.x - p.x, view.point.z - p.z)
        guard clock.playback.motion == .walk && clock.playback.active && !probe.wall(before: way) else {
            passWall(view, way: way, probe: probe, random: &random)
            return
        }

        wait = 0
        let turn = approach(goal: bearing, harry: way, delta: view.step.delta)
        if view.step.control > 0 {
            attack(view, distance: bearing.distance, turn: turn, random: &random, cry: cry)
        }
    }

    /// Returns what is left of the turn.
    private mutating func approach(goal: EnemyBearing, harry: SIMD2<Int>, delta: Int) -> Int {
        var turn = goal.turn
        let turnsAround = abs(turn) > Self.quarter
        if snapping {
            yaw = CombatAngles.angle(harry.x, harry.y)
        } else if turnsAround {
            walk(at: 0, by: Self.brake, delta: delta)
        } else {
            walk(at: (Self.quarter - abs(turn)) * 4, by: Self.gain, delta: delta)
        }

        // Half a turn a second in each pass. These passes also run after it has snapped to Harry.
        let threshold = (delta >> 2) + 1
        for _ in 0..<(turnsAround ? 4 : 3) {
            if abs(turn) > threshold {
                steer(rate: delta >> 1, threshold: threshold, turn: turn)
                turn = GroanerMovement.signed(goal.heading - yaw)
            }
            if abs(turn) < threshold || goal.distance > Self.close { break }
        }
        return turn
    }

    /// Unlike in the other maps, neither Harry's height nor his protection after a hit matters.
    private mutating func attack(
        _ view: StalkerView, distance: Int, turn: Int, random: inout CombatRandom,
        cry: (Cry, inout CombatRandom) -> Void
    ) {
        // Nobody grabs while another one is at it.
        if view.grabbed || grabbing || random.rand16(.decision) & 1 != 0 {
            let reaches =
                distance < Self.swipeReach
                && (distance > Self.tooClose || random.rand16(.decision) & 3 == 0)
            if reaches && abs(turn) < Self.quarter && view.alive {
                beginSwipe()
                cry(.attack, &random)
                return
            }
        } else if distance > Self.grabReach.lowerBound && distance < Self.grabReach.upperBound
            && abs(turn) < Self.sixth && view.alive
        {
            beginGrab(player: view.yaw)
            return
        }

        if distance < Self.tooClose { state = .wander }
    }

    /// Follows a free way along a wall, or stands up first.
    private mutating func passWall(
        _ view: StalkerView, way: SIMD2<Int>, probe: some PursuitProbe, random: inout CombatRandom
    ) {
        let delta = view.step.delta
        walk(at: Self.detourSpeed, by: Self.gain, delta: delta)
        if wait == 0 {
            heading =
                probe.heading(toward: way, distance: Self.detour, approach: true, random: &random) ?? yaw - 2048
        }
        wait += delta
        if wait > Self.detourTime && view.step.control > 0 && random.rand16(.decision) & 15 == 0 { wait = 0 }

        if snapping {
            yaw = heading
        } else {
            steer(
                rate: delta >> 1, threshold: (delta >> 2) + 1, turn: GroanerMovement.signed(heading - yaw))
        }
    }
}
