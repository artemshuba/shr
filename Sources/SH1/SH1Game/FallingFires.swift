import SH1Assets

/// The fire that falls around Harry at the end of MAP7_S03, `D_800F3D48` with func_800DA774 and func_800D917C, and the
/// embers and the star that a scene has with it. It runs on the frames of the original.
struct FallingFires: Sendable {
    typealias Vector = SIMD3<Int>

    /// What there is to see of a flame on one frame.
    struct Picture: Equatable, Sendable {
        /// Native Q12
        let position: Vector
        let frame: LightningSprite.Frame
        /// Q12
        let size: Int
        /// 8 bits
        let light: Int
        /// Whether it stands upright, turned to the camera, and rolls towards its way, func_800D8D90. All others lie
        /// flat on the screen.
        let rolls: Bool
    }

    /// What a scene asks for on one frame.
    struct Order: Sendable {
        let scene: FallingFireAssets.Scene
        /// The number of the step that the scene has come to.
        let step: Int
        /// The steps that the scene has gone through since the last frame of the original. One that does not last until
        /// the next frame still puts out the fire or starts one.
        var passed = [Int]()
        /// An ember bursts when a draw has none of these bits.
        var burstMask: Int?
        /// Whether the embers and the time that voices need stand still, `D_800F4838`.
        var holdsEmbers = false
        /// Which of the stars shine. One can shine twice.
        var stars = [Int]()
        /// How loud the embers burst from the next one on, Q8. Nil leaves it as it is.
        var emberVolume: Int?
    }

    /// The star with the angle that its spikes have turned by, 4096 units a turn.
    struct Star: Equatable, Sendable {
        /// Native Q8
        let place: Vector
        let angle: Int
    }

    /// What makes itself heard.
    struct Sound: Equatable, Sendable {
        let cue: CombatCue
        /// Native Q12
        let place: Vector
        /// Q8
        let volume: Int
    }

    static let count = 80
    /// How a flame falls: 15 degrees from the vertical at 5 m a second, native Q12.
    static let roll = 170
    private static let speed = 20480
    private static let velocity = Vector(
        (CombatAngles.sine(roll) * speed) >> 12, (CombatAngles.sine(roll + 1024) * speed) >> 12, 0)
    /// 0x6486, twice pi in Q12.
    private static let turn = 25734
    /// The brightest flame is in the middle of the ring: 10 m in Q12, and Q12 metres for a level of light.
    private static let reach = 40960, dimming = 320
    /// Nothing falls deeper than this, Q12.
    private static let depth = 20480
    /// Seconds in Q12 that a flame burns and that it takes to die.
    private static let burning = 20480, dying = 2867
    /// What is left after a frame of the speed of a spark and of the light of a dying flame, Q12.
    private static let sparkDrag = 3276, dim = 3686
    private static let sparkCount = 5
    /// The pictures on which a shred comes off a falling flame and a wisp off one on the ground.
    private static let shredPicture = 7, wispPicture = 5
    /// Q12
    private static let one = 4096
    /// More flames at once than this start the random numbers over.
    private static let crowd = 50
    /// Q8, how loud a flame catches fire.
    private static let flameVolume = 255
    /// How far the star turns each time that it is drawn.
    private static let starTurn = 4

    private(set) var pictures = [Picture]()
    /// What has sounded in the last frame.
    private(set) var sounds = [Sound]()
    /// Nil for a scene without them.
    private(set) var embers: Embers?
    private(set) var stars = [Star]()
    private var fires = [FallingFire?](repeating: nil, count: Self.count)
    private var voices: FireVoices
    private var starAngle = 0
    /// The step of the last frame, `D_800EDA0C`.
    private var lastStep: Int?
    private let assets: FallingFireAssets
    private let emberAssets: EmberAssets

    /// The flames on the ground with their numbers.
    var burning: [(slot: Int, fire: FallingFire)] {
        fires.enumerated().compactMap { slot, fire in
            guard let fire, fire.kind == .flame else { return nil }

            return (slot, fire)
        }
    }
    /// How many there are, for tests.
    var living: [FallingFire] { fires.compactMap { $0 } }

    /// func_800D947C and func_800D7E50
    ///
    /// - Parameter middle: Where embers burst, native Q12. Nil for a scene without them.
    init(_ assets: FallingFireAssets, embers emberAssets: EmberAssets, around middle: Vector? = nil) {
        self.assets = assets
        self.emberAssets = emberAssets
        embers = middle.map { Embers(around: $0) }
        voices = FireVoices(assets.soundWaits)
    }

    /// One frame, func_800E9874 with what the scene does before it.
    ///
    /// - Parameters:
    ///   - order: Nil once nothing new comes.
    ///   - project: RotTransPers. Where a point is on the screen, in pixels from its middle. Native Q8
    ///   - floor: The height of the ground at a place on the map. Both are native Q12.
    mutating func advance(
        _ delta: Int, order: Order?, random: inout CombatRandom, project: (Vector) -> SIMD2<Int>,
        floor: (SIMD2<Int>) -> Int
    ) {
        pictures = []
        sounds = []
        stars = []
        if let order { obey(order, delta: delta, random: &random) }
        if order?.holdsEmbers != true {
            voices.advance(delta)
            embers?.advance(delta, project: project)
        }
        for index in fires.indices where fires[index]?.isNew == false {
            run(index, delta: delta, random: &random, floor: floor)
            // func_800D9114
            if let drift = fires[index]?.drift { fires[index]?.position.z += (drift * delta) >> 12 }
        }
        for index in fires.indices where fires[index]?.isNew == true {
            fires[index]?.isNew = false
            run(index, delta: delta, random: &random, floor: floor)
        }
    }

    /// The end of func_800E62CC and of func_800E86BC.
    private mutating func obey(_ order: Order, delta: Int, random: inout CombatRandom) {
        if let mask = order.burstMask, random.rand16(.fire) & mask == 0, let volume = embers?.volume,
            let place = embers?.burst(emberAssets, voices: &voices, random: &random)
        {
            sounds.append(Sound(cue: .emberBurst, place: place, volume: volume))
        }
        if let volume = order.emberVolume { embers?.volume = volume }
        for index in order.stars {
            stars.append(Star(place: emberAssets.stars[index], angle: starAngle))
            starAngle += Self.starTurn
        }

        for step in order.passed where step != order.step && step != lastStep {
            for source in assets.sources(order.scene, step: step) where source.startsOnce || source.kind == .clearing {
                feed(from: source, delta: delta, random: &random)
            }
            lastStep = step
        }
        for source in assets.sources(order.scene, step: order.step)
        where !source.startsOnce || order.step != lastStep {
            feed(from: source, delta: delta, random: &random)
        }
        lastStep = order.step
    }

    // MARK: - New fire

    /// func_800DA774 with func_800DA08C and func_800DA178
    private mutating func feed(from source: FallingFireAssets.Source, delta: Int, random: inout CombatRandom) {
        guard source.kind != .clearing else {
            random.restart()
            fires = [FallingFire?](repeating: nil, count: Self.count)
            return
        }

        func area(_ radius: Int) -> Int { (((radius * radius) >> 12) * Self.turn) >> 12 }
        let rate = ((area(source.radii.y) - area(source.radii.x)) * source.density) >> 12
        // All the flames of the time that it stands for appear at once.
        let span = abs(source.ages.y - source.ages.x), time = source.startsOnce && span > 0 ? span : delta
        let amount = (rate * time) >> 12
        let extra = random.rand16(.fire) % Self.one < amount % Self.one ? 1 : 0
        let count = amount / Self.one + extra
        if count > Self.crowd { random.restart() }
        for _ in 0..<count { drop(from: source, random: &random) }
    }

    /// func_800DA550
    private mutating func drop(from source: FallingFireAssets.Source, random: inout CombatRandom) {
        guard let index = freeIndex else { return }

        // func_800DA1F4
        let span = (source.radii.y - source.radii.x) >> 3
        let way = random.rand16(.fire) / (32767 / span + 1) * 8, distance = source.radii.x + way
        let angle = random.rand16(.fire)
        var place = source.place
        place.x += (CombatAngles.sine(angle) * distance) >> 12
        place.z += (CombatAngles.sine(angle + 1024) * distance) >> 12

        let size = Self.pick(source.sizes, random: &random), age = Self.pick(source.ages, random: &random)
        let light = (Self.reach - way) / Self.dimming
        var fire: FallingFire
        if source.kind == .burning {
            fire = FallingFire(
                .flame, at: place, size: size * 2, light: light, frame: random.rand16(.fire) / Self.one)
            fire.timer = age
        } else {
            // func_800DA4B4. It comes to the ground below the place.
            place.x += Self.velocity.x * place.y / Self.velocity.y
            place &+= (Self.velocity &* age) &>> 12
            fire = FallingFire(.streak, at: place, velocity: Self.velocity, size: size, light: light)
        }
        fire.drift = source.drift
        fires[index] = fire
    }

    /// func_800DA4EC. The PS1 divides by zero where both ends are the same, which takes 1 away.
    private static func pick(_ range: SIMD2<Int>, random: inout CombatRandom) -> Int {
        let draw = random.rand16(.fire), low = min(range.x, range.y), span = abs(range.y - range.x)
        guard span > 0 else { return low - 1 }

        return low + draw / (32767 / span + 1)
    }

    /// func_800D905C
    private var freeIndex: Int? { fires.firstIndex { $0 == nil } }

    private mutating func add(_ fire: FallingFire) {
        guard let index = freeIndex else { return }

        fires[index] = fire
    }

    // MARK: - Update

    private mutating func run(
        _ index: Int, delta: Int, random: inout CombatRandom, floor: (SIMD2<Int>) -> Int
    ) {
        switch fires[index]?.kind {
        case .streak: fall(index, delta: delta, random: &random, floor: floor)
        case .landed: catchFire(index, delta: delta)
        case .flame: burn(index, delta: delta, random: &random)
        case .spark: fly(index, sprite: assets.spark, delta: delta, drag: Self.sparkDrag)
        case .shred: fly(index, sprite: assets.shred, delta: delta)
        case .wisp: fly(index, sprite: assets.wisp, delta: delta)
        case .drip: fly(index, sprite: assets.spark, delta: delta)
        case nil: break
        }
    }

    /// func_800D9DF8
    private mutating func fall(
        _ index: Int, delta: Int, random: inout CombatRandom, floor: (SIMD2<Int>) -> Int
    ) {
        guard var fire = fires[index] else { return }

        fire.move(delta)
        let isGone = fire.position.y > Self.depth
        if !isGone {
            let ground = floor([fire.position.x, fire.position.z])
            if ground < fire.position.y {
                fire.position.y = ground
                fire.kind = .landed
                for _ in 0..<Self.sparkCount { scatter(fire, random: &random) }
            }
        }

        let picture = fire.turn(assets.streak).picture
        fires[index] = isGone ? nil : fire
        if picture == Self.shredPicture { tear(fire, random: &random) }
        // Nothing more is drawn once it has landed.
        if fire.kind == .streak { show(fire, assets.streak.frames[picture], rolls: true) }
    }

    /// The step in between, on which there is nothing to see.
    private mutating func catchFire(_ index: Int, delta: Int) {
        fires[index]?.kind = .flame
        fires[index]?.phase = .kindles
        fires[index]?.size *= 2
        fires[index]?.timer = Self.burning
        fires[index]?.burn(delta)
    }

    /// func_800D9C20
    private mutating func burn(_ index: Int, delta: Int, random: inout CombatRandom) {
        guard var fire = fires[index] else { return }

        if fire.phase == .kindles {
            fire.show(random.rand16(.fire) / Self.one)
            if voices.take(&random) {
                sounds.append(Sound(cue: .groundFire, place: fire.position, volume: Self.flameVolume))
            }
            fire.phase = .burns
        }

        let picture = fire.turn(assets.flame).picture
        var isOver = false
        if fire.phase == .burns {
            if picture == Self.wispPicture { rise(from: fire) }
            if random.rand16(.fire) == 0 { drip(from: fire) }
            if fire.timer < 0 {
                fire.timer = Self.dying
                fire.phase = .dies
            }
        } else {
            fire.light = (fire.light * Self.dim) >> 12
            isOver = fire.timer < 0
        }
        fire.burn(delta)
        fires[index] = isOver ? nil : fire
        show(fire, assets.flame.frames[picture])
    }

    /// func_800D95D4 and func_800D9740
    private mutating func fly(_ index: Int, sprite: LightningSprite, delta: Int, drag: Int = Self.one) {
        guard var fire = fires[index] else { return }

        fire.move(delta)
        let turn = fire.turn(sprite)
        fire.velocity = (fire.velocity &* drag) &>> 12
        fires[index] = turn.isOver ? nil : fire
        show(fire, sprite.frames[turn.picture], rolls: fire.kind == .shred)
    }

    private mutating func show(_ fire: FallingFire, _ frame: LightningSprite.Frame, rolls: Bool = false) {
        pictures.append(
            Picture(position: fire.position, frame: frame, size: fire.size, light: fire.light, rolls: rolls))
    }

    // MARK: - What comes off

    /// func_800D982C
    private mutating func tear(_ fire: FallingFire, random: inout CombatRandom) {
        guard freeIndex != nil else { return }

        let share = random.rand16(.fire) / 41 + 0x4cc
        add(
            FallingFire(
                .shred, at: fire.position, velocity: (fire.velocity &* share) &>> 12, size: fire.size,
                light: fire.light))
    }

    /// func_800D997C
    private mutating func scatter(_ fire: FallingFire, random: inout CombatRandom) {
        guard freeIndex != nil else { return }

        let angle = random.rand16(.fire)
        add(
            FallingFire(
                .spark, at: [fire.position.x, 0, fire.position.z],
                velocity: [CombatAngles.sine(angle), 0, CombatAngles.sine(angle + 1024)], size: fire.size * 2,
                light: fire.light))
    }

    /// func_800D9AA0
    private mutating func rise(from fire: FallingFire) {
        add(
            FallingFire(
                .wisp, at: fire.position &+ [0, (fire.size * -1024) >> 12, 0], velocity: [0, -fire.size, 0],
                size: fire.size, light: fire.light))
    }

    /// func_800D9B90
    private mutating func drip(from fire: FallingFire) {
        add(FallingFire(.drip, at: fire.position, velocity: [0, Self.one, 0], size: fire.size, light: fire.light))
    }
}
