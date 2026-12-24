import SH1Assets

/// Mind and legs of one Stalker, without its health, voice and contacts.
struct StalkerControl: Sendable {
    /// Native control IDs.
    enum State: Int, Sendable {
        /// Runs for Harry whether it notices him or not. Only the prologue has it.
        case haunt = 2
        case chase, wander, swipe, grab
        /// Reels from a hit and then stands.
        case stagger
        case rise
        /// On the ground after it let go of Harry or fell.
        case down
        case dead
    }

    /// Stalker_Init. How a map wants its Stalkers to behave.
    enum Spawn: Sendable {
        /// Step 8. Wanders and never attacks until it is hit.
        case harmless
        /// Step 7. Strolls around its spot until Harry comes within 2 m.
        case strolling
        /// Step 3. Hunts Harry and mostly grabs his legs.
        case hunting
        /// Step 11. Hunts Harry and mostly swipes.
        case swiping
        /// Step 6. Never lets go of Harry, and swipes as often as it grabs.
        case relentless
    }

    /// What it shouts. The voice decides whether anything is heard.
    enum Cry: Sendable {
        case notice, attack, hurt, grab
    }

    /// The head turns to Harry within 3 m and 45 degrees, by 45 degrees a second.
    private static let watchRange = 12288, watchAngle = 512
    /// How much faster it runs while the camera does not see it. The prologue brings it back much sooner.
    private static let unseenPace = 2, unseenHauntPace = 8

    var state = State.wander
    var clock: StalkerClock
    var speed = 0
    var fallSpeed = 0
    var yaw: Int
    /// The way it turns to while wandering or walking around a wall.
    var heading = 0
    /// angle_114. How far the head turns towards Harry from the body.
    private(set) var twist = 0
    /// Where it last saw or heard Harry, or its first spot.
    var target: SIMD2<Int>
    /// Wandering: how long it has had Harry in sight. Chasing: the age of
    /// the current way around a wall, zero without one. Holding: time towards
    /// the next drain.
    var wait = 0
    /// Time since it last saw or heard Harry.
    var unseen = 0

    /// Flag_0. It may attack.
    var hostile: Bool
    /// Flag_2. Three attacks in four are swipes, otherwise one in four.
    let prefersSwipe: Bool
    /// How far it sees depends on its map.
    let shortSighted: Bool
    /// Flag_1. It goes back to ``State/haunt`` after everything else.
    let relentless: Bool
    /// Flag_3. A wandering Stalker turns to a new way.
    var turning = false
    /// Flag_4. A wandering Stalker turns away from an obstacle.
    var avoiding = false
    /// Flag_10. It knows that Harry is there.
    var aware = false
    /// Flag_11
    var strolling: Bool
    /// Flag_WarpRotation. Off the screen it turns at once and runs twice as
    /// fast for this update.
    var snapping = false
    /// Flag_Falling, from the previous update.
    var falling = false
    /// Flag_7. It is still so low that a hit sends it back to the ground.
    var rising = false
    /// Flag_Moving. The Q12 heading of a push, which replaces its own movement.
    var slide: Int?
    /// CharaFlag_Unk2. Harry can finish it with a kick or a stomp.
    var helpless = false
    /// CharaGroupFlag_1 from this Stalker. Others stay out of its attack.
    var attacking = false
    /// CharaGroupFlag_0 from this Stalker, from the start of a grab until it
    /// lets go. Nobody else may grab Harry.
    var grabbing = false
    /// Flag_5. It has Harry by the legs.
    var caught = false
    var grab = StalkerGrab()
    /// offset_EC and offset_EE, a Q12 step on top of the speed. Used up by travel.
    var pull = SIMD2<Int>.zero

    /// sharedFunc_800D3308 drops all damage while a grab plays, but not
    /// during its link or the hold.
    var invulnerable: Bool {
        clock.playback.active && (clock.playback.motion == .grabFront || clock.playback.motion == .grabBehind)
    }

    init(at point: SIMD2<Int> = .zero, yaw: Int, spawn: Spawn, assets: StalkerAssets) {
        self.yaw = yaw
        target = point
        clock = StalkerClock(assets)
        relentless = spawn == .relentless
        hostile = spawn == .hunting || spawn == .swiping || spawn == .relentless
        prefersSwipe = spawn == .swiping
        shortSighted = assets.map.shortSighted
        strolling = spawn == .strolling
        // 2.5 s, enough to start the chase on the first lucky roll.
        if hostile { wait = 10240 }
        if relentless {
            state = .haunt
            wait = 4096
        }
    }

    /// The end of sharedFunc_800D6970, after the playback. The head follows Harry himself, not the point
    /// that the body runs for. It stays as it is while the Stalker has lost him.
    mutating func watch(_ view: StalkerView, from p: SIMD3<Int>) {
        let bearing = EnemyBearing(view.point &- p, yaw: yaw)
        let watching =
            (state == .chase || state == .haunt) && bearing.distance < Self.watchRange
            && abs(bearing.turn) < Self.watchAngle
        if watching && target != view.spot &+ view.lead { return }

        let goal = watching ? bearing.turn : 0, step = (view.step.delta * Self.watchAngle) >> 12
        // The original compares the turn, not the way to it, so a turn past Harry snaps back to him.
        let rises = watching ? goal > 0 : twist <= 0
        twist = rises ? min(goal, twist + step) : max(goal, twist - step)
    }

    /// sharedFunc_800D67FC. Returns the native Q12 displacement.
    mutating func travel(delta: Int, gravity: Int) -> SIMD3<Int> {
        fallSpeed += gravity
        yaw = GroanerMovement.signed(yaw)
        let heading = slide ?? yaw
        brakeSlide(delta: delta)
        let pace = !snapping ? 1 : state == .haunt ? Self.unseenHauntPace : Self.unseenPace
        let offset = EnemyStride.offset(speed: speed * pace, delta: delta, along: heading)
        snapping = false
        defer { pull = .zero }
        return [offset.x + pull.x, (delta * fallSpeed) >> 12, offset.y + pull.y]
    }

    mutating func integrate(at p: SIMD3<Int>, move: CombatMove) -> SIMD3<Int> {
        var next = p &+ move.offset
        if next.y > move.height {
            next.y = move.height
            fallSpeed = 0
        }
        falling = fallSpeed != 0
        return next
    }

    /// Chara_MoveSpeedUpdate
    mutating func accelerate(to limit: Int, by rate: Int, delta: Int) {
        let change = (delta * rate) >> 12
        speed = speed > limit ? max(limit, speed - change) : min(limit, speed + change)
    }

    /// Its own legs have no say while a push moves it.
    mutating func walk(at limit: Int, by rate: Int, delta: Int) {
        if slide == nil { accelerate(to: limit, by: rate, delta: delta) }
    }
}
