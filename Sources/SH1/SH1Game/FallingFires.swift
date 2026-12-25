import SH1Assets

/// The fire that falls around Harry as the boss of MAP7_S03 dies, `D_800F3D48` with func_800DA774 and func_800D917C.
/// It runs on the frames of the original.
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

    private(set) var pictures = [Picture]()
    /// Where flames have caught fire with a sound in the last frame, native Q12.
    private(set) var sounds = [Vector]()
    private var fires = [FallingFire?](repeating: nil, count: Self.count)
    private var voices: FireVoices
    private let assets: FallingFireAssets

    /// How many there are, for tests.
    var living: [FallingFire] { fires.compactMap { $0 } }

    init(_ assets: FallingFireAssets) {
        self.assets = assets
        voices = FireVoices(assets.soundWaits)
    }

    /// One frame.
    ///
    /// - Parameters:
    ///   - isFed: Whether more fire falls.
    ///   - floor: The height of the ground at a place on the map. Both are native Q12.
    mutating func advance(_ delta: Int, isFed: Bool, random: inout CombatRandom, floor: (SIMD2<Int>) -> Int) {
        pictures = []
        sounds = []
        if isFed { feed(delta, random: &random) }
        voices.advance(delta)
        for index in fires.indices where fires[index]?.isNew == false {
            run(index, delta: delta, random: &random, floor: floor)
        }
        for index in fires.indices where fires[index]?.isNew == true {
            fires[index]?.isNew = false
            run(index, delta: delta, random: &random, floor: floor)
        }
    }

    // MARK: - New fire

    /// func_800DA774 with func_800DA08C and func_800DA178
    private mutating func feed(_ delta: Int, random: inout CombatRandom) {
        let radii = assets.source.radii
        func area(_ radius: Int) -> Int { (((radius * radius) >> 12) * Self.turn) >> 12 }
        let rate = ((area(radii.y) - area(radii.x)) * assets.source.density) >> 12, amount = (rate * delta) >> 12
        let extra = random.rand16(.fire) % Self.one < amount % Self.one ? 1 : 0
        for _ in 0..<amount / Self.one + extra { drop(&random) }
    }

    /// func_800DA550
    private mutating func drop(_ random: inout CombatRandom) {
        guard let index = freeIndex else { return }

        // func_800DA1F4
        let source = assets.source, span = (source.radii.y - source.radii.x) >> 3
        let way = random.rand16(.fire) / (32767 / span + 1) * 8, distance = source.radii.x + way
        let angle = random.rand16(.fire)
        var place = source.place
        place.x += (CombatAngles.sine(angle) * distance) >> 12
        place.z += (CombatAngles.sine(angle + 1024) * distance) >> 12

        let size = Self.pick(source.sizes, random: &random), age = Self.pick(source.ages, random: &random)
        // func_800DA4B4. It comes to the ground below the place.
        place.x += Self.velocity.x * place.y / Self.velocity.y
        place &+= (Self.velocity &* age) &>> 12
        fires[index] = FallingFire(
            .streak, at: place, velocity: Self.velocity, size: size, light: (Self.reach - way) / Self.dimming)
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
            if voices.take(&random) { sounds.append(fire.position) }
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
