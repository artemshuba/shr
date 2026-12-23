import SH1Assets

/// How a hit moves a Stalker, from sharedFunc_800D3308.
extension StalkerControl {
    /// Harry stands at least this far to the side, 60 degrees.
    private static let side = 682
    /// Origin of a hit on a Stalker that already lay still.
    private static let atRest = -1

    func isBehind(_ player: Vector, from p: Vector) -> Bool {
        abs(EnemyBearing(player &- p, yaw: yaw).turn) >= Self.side
    }

    /// Slide along the push and an eighth of its own movement.
    mutating func shove(_ push: Vector, weight: Int) {
        let along = slide ?? yaw
        let impulse = Vector(
            push.x + (speed * CombatAngles.sine(along)) >> 15, 0,
            push.z + (speed * CombatAngles.sine(along + 1024)) >> 15)
        let bearing = EnemyBearing(impulse, yaw: 0)
        speed = (bearing.distance << 12) / weight
        slide = bearing.heading
    }

    /// `weak` tells that little health is left.
    mutating func react(behind: Bool, weak: Bool) {
        if state == .down {
            twitch()
        } else if rising {
            relapse(behind: behind)
        } else if weak {
            collapse(behind: behind)
        } else {
            recoil(behind: behind)
        }

        wait = 0
        turning = false
        avoiding = false
        strolling = false
    }

    /// A Stalker that falls or already twitches only slides.
    private mutating func twitch() {
        guard let pose = restingPose else { return }

        clock.link(pose.twitch)
        clock.origin = Self.atRest
    }

    /// It stays on its feet. The original ends a swipe here, but not a grab:
    /// a Stalker that is hit off Harry's legs still counts as holding him.
    private mutating func recoil(behind: Bool) {
        if state == .swipe { attacking = false }
        state = .stagger

        let motion = clock.playback.motion
        if motion != .recoilFront && motion != .recoilBehind { clock.link(behind ? .recoilBehind : .recoilFront) }
    }

    private mutating func collapse(behind: Bool) {
        state = .down
        let playback = clock.playback, key = playback.frame
        guard behind else {
            clock.entry = 0
            if (362...372).contains(key) {
                clock.origin = key - 362
                clock.entry = (364...367).contains(key) ? 2 : 1
            }
            clock.link(.fallBack)
            return
        }

        // The entry only tells the hull which pose this interrupts.
        switch playback.motion {
        case .riseBack where playback.active:
            clock.entry = 23
            clock.origin = key - 107
            clock.link(.fallFront)
        case .riseFront where playback.active:
            clock.entry = 25
            clock.origin = key - 129
            clock.link(.fallFront)
        case .riseThrown where playback.active:
            clock.entry = 27
            clock.origin = key - 158
            clock.link(.fallFront)
        default:
            clock.entry = 83
            clock.link(.buckle)
        }
    }

    /// Fall back from the point that it had reached while getting up.
    private mutating func relapse(behind: Bool) {
        state = .down
        rising = false
        switch clock.playback.motion {
        case .riseBack: relapseBack(behind: behind)
        case .riseFront: relapseFront()
        default: relapseThrown()
        }
    }

    private mutating func relapseBack(behind: Bool) {
        guard clock.playback.active else {
            clock.origin = 0
            clock.link(.hitBack)
            return
        }

        let key = clock.playback.frame
        clock.origin = key - 107
        switch key {
        case 107...108: clock.link(.hitBack)
        case 109...112:
            clock.entry = key == 109 ? 2 : key == 110 ? 1 : 0
            clock.link(behind ? .relapseLowBehind : .relapseLow)
        case 113...117:
            clock.entry = key >= 116 ? 1 : 2
            clock.link(behind ? .relapseMiddleBehind : .relapseMiddle)
        default: clock.link(behind ? .relapseHighBehind : .relapseHigh)
        }
    }

    private mutating func relapseFront() {
        guard clock.playback.active else {
            clock.origin = 0
            clock.link(.hitFront)
            return
        }

        let key = clock.playback.frame, origin = key - 129
        clock.origin = origin
        switch key {
        case 129...135: clock.link(.hitFront)
        case 136...141:
            clock.entry = (12 - origin) >> 1
            clock.link(.relapseFrontLow)
        default:
            clock.entry =
                switch key {
                case 142: 5
                case 143...144: 4
                case 145...146: 3
                case 147...148: 2
                default: 1
                }
            clock.link(.relapseFrontHigh)
        }
    }

    private mutating func relapseThrown() {
        guard clock.playback.active else {
            clock.origin = 0
            clock.link(.hitThrown)
            return
        }

        let key = clock.playback.frame
        clock.origin = key - 158
        switch key {
        case 158...159: clock.link(.hitThrown)
        // The same keys take it back down.
        case 160...168: clock.redirect(.sinkThrown)
        default:
            clock.entry = 0
            clock.link(.relapseFrontHigh)
        }
    }
}
