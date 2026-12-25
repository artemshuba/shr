import SH1Assets

/// Floatstinger_ControlUpdate: what the moth is up to, how it takes hits and when it attacks.
///
/// Times are Q12 seconds, places native Q12, angles 4096 units a turn.
struct FloatstingerControl: Sendable {
    /// model.controlState. The state of the scene before the fight is left out, and so are two that nothing starts.
    enum State: Int, Sendable {
        /// Flies around Harry, stings and spits.
        case hunt = 2
        case flinch
        case die = 6
    }

    /// The joints that an attack needs, from the last pose.
    struct Body {
        let mouth: SIMD3<Int>
        /// collision.box.bottomExtent
        let lowest: Int
    }

    /// Where Harry is, which decides how the moth comes for him.
    private enum Ground { case ledge, edge, floor }

    /// How often two attacks come, D_800D785C.
    private static let easyPause = 16384, normalPause = 13107, hardPause = 9830
    private static let easyHealth = 4000 * 4096, hardHealth = 6000 * 4096
    /// It takes this much damage at once, and this much more in a second.
    private static let easyBudget = 500 * 4096, budget = 300 * 4096, recovery = 150 * 4096
    /// So many points make it flinch, and so many make it angry.
    private static let flinchPoints = 1000, angerPoints = 1200
    /// How long it stays angry, 24 s and up to 16 s more.
    private static let angerTime = 98304, angerSpread = 65536
    /// It stings at the same height within 1.5 m.
    private static let stingHeight = 204, stingReach = 6144
    /// It spits within 6.5 m and only this high over the map, 8 m.
    private static let spitReach = 26624, spitHeight = 32768
    /// It has to fly to Harry within a quarter of a turn, and look at him: 30° for the sting and 15° for the acid.
    private static let flightCone = 1024, stingCone = 341, spitCone = 170
    /// The keys of both attacks that still steer, and those that sting.
    private static let steeringKeys = 1...17, stingKeys = 18...24
    /// The keys with the cry before the sting.
    private static let cryKeys = 1...3
    /// How far over its position the sounds are.
    private static let cryHeight = 16384, stingSound = 4096, voice = 14336
    private static let volume = 128, cryVolume = 32
    /// How many frames back it remembers Harry.
    private static let memory = 8

    /// The ledge in the middle of the roof and the edge west of it, X and Z.
    private static let ledge = (low: SIMD2(-491_520, 393_216), high: SIMD2(-471_040, 421_888))
    private static let edge = (low: SIMD2(-495_616, 393_216), high: SIMD2(-491_520, 421_888))
    private static let ledgeCenter = SIMD2(-481_280, 409_600)
    /// How close it comes: 0.6 m to sting and 1.2 m before.
    private static let stingGap = 2457, gap = 4915
    /// How high it flies at the ledge and over the floor.
    private static let ledgeHeight = -4096, floorHeight = 8192
    /// At the edge it waits 2.5 m west of Harry and a little under his feet.
    private static let edgeGap = 10240, edgeDrop = 3276

    private(set) var state = State.hunt
    var playback: EnemyPlayback<FloatstingerMotion>
    var flight: FloatstingerFlight
    private(set) var flinch: FloatstingerFlinch
    private(set) var health: Int
    /// FloatstingerFlag_0
    private(set) var isAngry: Bool
    /// EventFlag_350. The scene of its death begins.
    private(set) var isDefeated = false
    /// EventFlag_351. The scene lets it fall.
    var mayFall = false
    private(set) var events = [FloatstingerEvent]()
    /// The damage since the last look, whole points, and what has just come in.
    private var pain = 0, anger = 0, load = 0
    /// field_100 and field_FC: how long it stays angry and until the next acid.
    private var angerLeft = 0, pauseLeft = 0
    private var hasCried = false, hasStung = false
    /// D_800DB8C8, the last places of Harry, the newest first.
    private var trail = [SIMD3<Int>](repeating: .zero, count: memory)
    private let difficulty: CombatDifficulty
    private let bends: [FloatstingerAssets.Bend]
    private(set) var meter = PollMeter()

    init(at position: SIMD3<Int>, yaw: Int, difficulty: CombatDifficulty, assets: FloatstingerAssets) {
        self.difficulty = difficulty
        bends = assets.bends
        flight = FloatstingerFlight(at: position, yaw: yaw)
        flinch = FloatstingerFlinch(assets.bends)
        health = difficulty == .hard ? Self.hardHealth : Self.easyHealth
        isAngry = difficulty == .hard
        playback = EnemyPlayback(.hover, tracks: assets.tracks)
    }

    /// Whether it swings its tail.
    var isStinging: Bool { playback.motion == .sting && playback.active }
    /// The tail can hit on this update.
    var strikes: Bool { state == .hunt && isStinging && Self.stingKeys.contains(playback.frame) }
    private var isHovering: Bool { playback.motion == .hover && playback.active }

    // MARK: - Damage

    /// func_800D1968
    mutating func take(_ damage: Int, isHarryDead: Bool, step: CombatStep) {
        meter.advance(step)
        events.removeAll(keepingCapacity: true)
        load = max(load - meter.amount(Self.recovery), 0)
        if damage > 0 { hurt(damage, isHarryDead: isHarryDead) }
        if anger > Self.angerPoints && state == .hunt && isHovering {
            pain = 0
            anger = 0
            state = .flinch
            flinch.angers = true
        }
    }

    private mutating func hurt(_ damage: Int, isHarryDead: Bool) {
        let budget = difficulty == .easy ? Self.easyBudget : Self.budget
        load += damage
        let counted = max(damage - max(load - budget, 0), 0)
        load = min(load, budget)
        health = max(health - counted, isHarryDead ? 1 : 0)
        pain += counted >> 12
        anger += counted >> 12
        events.append(.play(.mothHurt, at: flight.position, volume: Self.volume))

        let hasEnough = pain > Self.flinchPoints || anger > Self.angerPoints
        guard health == 0 || (hasEnough && state == .hunt && isHovering) else { return }

        pain = 0
        state = .flinch
        if anger > Self.angerPoints {
            anger = 0
            flinch.angers = true
        }
    }

    // MARK: - Update order

    /// The original decides once per frame. In between the moth only goes on with what it does.
    mutating func act(
        _ view: FloatstingerView, body: Body, roof: FloatstingerRoof, random: inout CombatRandom
    ) {
        switch state {
        case .hunt:
            if view.poll {
                hunt(view, body: body, roof: roof, random: &random)
            } else {
                flight.turn(meter)
            }
        case .flinch: flinch(view.step.delta, random: &random)
        case .die: die()
        }
    }

    /// The first half of func_800D37E8.
    mutating func animate(_ step: CombatStep, tracks: EnemyTracks<FloatstingerMotion>) {
        let track = tracks[playback.motion]
        if isStinging && Self.cryKeys.contains(playback.frame) && !hasCried {
            hasCried = true
            play(.mothCry, above: Self.cryHeight, volume: Self.cryVolume)
        }

        let rate =
            switch playback.motion {
            case _ where !playback.active: track.link
            case .hover: flight.wingRate
            case .sting: Self.stingRate(difficulty)
            default: track.rate
            }
        playback.tick(delta: step.delta, rate: rate, keys: track.keys, following: track.next)
    }

    /// Keys a second, Q12.
    private static func stingRate(_ difficulty: CombatDifficulty) -> Int {
        switch difficulty {
        case .easy: 26 * 4096
        case .normal: 32 * 4096
        case .hard: 38 * 4096
        }
    }

    private mutating func play(_ cue: CombatCue, above height: Int, volume: Int = volume) {
        events.append(.play(cue, at: flight.position &- [0, height, 0], volume: volume))
    }

    // MARK: - Hunt

    /// func_800D1BF8
    private mutating func hunt(
        _ view: FloatstingerView, body: Body, roof: FloatstingerRoof, random: inout CombatRandom
    ) {
        let harry = view.harry.position, (ground, goal) = goal(for: harry, lowest: body.lowest, roof: roof)
        func steer(_ random: inout CombatRandom) {
            flight.steer(
                to: goal, facing: CombatAngles.angle(harry.x - goal.x, harry.z - goal.z), isAngry: isAngry,
                lowest: body.lowest, roof: roof, view: view, meter: meter, random: &random)
        }

        flight.keepCourse()
        if isHovering {
            steer(&random)
            angerLeft = max(angerLeft - view.step.control, 0)
            pauseLeft = max(pauseLeft - view.step.control, 0)
            choose(view, on: ground, random: &random)
        } else if isStinging {
            if Self.steeringKeys.contains(playback.frame) {
                steer(&random)
                hasStung = false
            } else if Self.stingKeys.contains(playback.frame) {
                sting()
            }
        } else if playback.motion == .spit && playback.active {
            if Self.steeringKeys.contains(playback.frame) {
                steer(&random)
            } else {
                flight.hold()
                if pauseLeft == 0 { spit(view, from: body.mouth, random: &random) }
            }
        }

        trail.removeLast()
        trail.insert(harry, at: 0)
    }

    /// Where it wants to be.
    private func goal(
        for harry: SIMD3<Int>, lowest: Int, roof: FloatstingerRoof
    ) -> (ground: Ground, goal: SIMD3<Int>) {
        let gap = isStinging ? Self.stingGap : Self.gap, place = SIMD2(harry.x, harry.z)
        func isIn(_ area: (low: SIMD2<Int>, high: SIMD2<Int>)) -> Bool {
            all(place .> area.low) && all(place .< area.high)
        }

        if isIn(Self.ledge) {
            // It stays on the same side of the ledge as Harry.
            let offset = place &- Self.ledgeCenter
            let way = GroanerMovement.offset(
                FloatstingerFlight.length(offset.x, offset.y) + gap, along: CombatAngles.angle(offset.x, offset.y))
            return (.ledge, [Self.ledgeCenter.x + way.x, Self.ledgeHeight, Self.ledgeCenter.y + way.y])
        }
        if isIn(Self.edge) { return (.edge, [harry.x - Self.edgeGap, harry.y + Self.edgeDrop, harry.z]) }

        let own = flight.position
        let way = GroanerMovement.offset(gap, along: CombatAngles.angle(own.x - harry.x, own.z - harry.z))
        let goal = SIMD3(harry.x + way.x, Self.floorHeight, harry.z + way.y)
        let push = roof.push(goal, lowest: lowest, yaw: flight.yaw) ?? .zero
        return (.floor, goal &+ [push.x, 0, push.y])
    }

    private mutating func choose(_ view: FloatstingerView, on ground: Ground, random: inout CombatRandom) {
        let own = flight.position, harry = view.harry.position
        let distance = FloatstingerFlight.length(harry.x - own.x, harry.z - own.z)
        let way = CombatAngles.angle(harry.x - own.x, harry.z - own.z)
        func faces(_ cone: Int) -> Bool {
            abs(GroanerMovement.signed(way - flight.heading)) < Self.flightCone
                && abs(GroanerMovement.signed(way - flight.yaw)) < cone
        }

        if abs(harry.y - own.y) < Self.stingHeight, distance < Self.stingReach, ground != .edge,
            random.rand16(.decision) % 4 != 0
        {
            guard !view.harry.isDead, faces(Self.stingCone), view.harry.isVulnerable,
                random.rand16(.decision) % 8 == 0
            else { return }

            playback.link(.sting)
            hasCried = false
        } else if pauseLeft == 0, distance < Self.spitReach, faces(Self.spitCone), abs(own.y) < Self.spitHeight,
            view.harry.isVulnerable, random.rand16(.decision) % 4 == 0
        {
            playback.link(.spit)
        }
    }

    private mutating func sting() {
        flight.hold()
        if !hasStung {
            hasStung = true
            play(.mothSting, above: Self.stingSound)
        }
        calm()
    }

    private mutating func spit(_ view: FloatstingerView, from mouth: SIMD3<Int>, random: inout CombatRandom) {
        let aim = FloatstingerSpit.aim(at: view.harry, past: trail[Self.memory - 1], random: &random)
        play(.mothSpit, above: Self.voice)
        events.append(.spit(from: mouth, to: aim))
        if isAngry {
            for side in FloatstingerSpit.sides(of: aim, yaw: flight.yaw, random: &random) {
                events.append(.spit(from: mouth, to: side))
            }
        }

        let pause =
            switch difficulty {
            case .easy: Self.easyPause
            case .normal: Self.normalPause
            case .hard: Self.hardPause
            }
        // Three to four quarters of it.
        pauseLeft = (pause * (3072 + random.rand16(.decision) % 1024)) >> 12
        calm()
    }

    /// Its anger ends with an attack. On Hard it never does.
    private mutating func calm() {
        if difficulty != .hard && angerLeft == 0 { isAngry = false }
    }

    // MARK: - Flinch and death

    /// func_800D2B90
    private mutating func flinch(_ delta: Int, random: inout CombatRandom) {
        if health == 0 { isDefeated = true }
        flight.restWings()
        guard flinch.isDone else {
            flinch.advance(delta, bends: bends)
            flight.brake(meter, isAngry: isAngry)
            return
        }

        if flinch.angers {
            angerLeft = Self.angerTime + random.rand16(.decision) % Self.angerSpread
            isAngry = true
        }
        flinch.reset()
        state = health != 0 ? .hunt : .die
    }

    /// func_800D3564
    private mutating func die() {
        flight.rest()
        guard mayFall, playback.motion != .fall else { return }

        playback.link(.fall)
        play(.mothDeath, above: Self.voice)
    }
}
