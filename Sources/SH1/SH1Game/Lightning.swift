import SH1Assets

/// All the lightning around the boss with its sparks and sounds, `D_800F48A8` in the decompilation. It runs on the
/// frames of the original.
struct Lightning: Sendable {
    typealias Vector = SIMD3<Int>

    enum Event: Equatable, Sendable {
        /// Native Q12.
        case play(CombatCue, at: Vector, volume: Int)
        /// Lightning has hit Harry. Q12
        case shock(damage: Int)
    }

    /// What the lightning needs to know on a frame.
    struct Scene {
        /// Q12 seconds
        let delta: Int
        let harry: Vector
        /// Native Q8
        let chest: Vector
        let assets: LightningAssets
        /// Whether a point is in front of the camera, native Q8. What nobody sees does not fade.
        let isAhead: (Vector) -> Bool
    }

    static let mostBolts = 30, mostSparks = 80
    /// Every further hit within 0.8 s does half as much as the one before. Q12
    private static let combo = 3276
    /// 1.5 m, how far from a hand lightning gathers.
    private static let gatherRadius = 6144
    /// 2.667 in Q12 and one less, what gives a random number of 0, 1 or 2.
    private static let third = 10923

    private let style: LightningStyle
    /// A place in the pool stays empty until a new bolt or spark takes it.
    private(set) var bolts = [LightningBolt?](repeating: nil, count: mostBolts)
    private(set) var sparks = [LightningSpark?](repeating: nil, count: mostSparks)
    /// What the sparks look like on this frame.
    private(set) var pictures = [LightningSpark.Picture]()
    /// The sparks of this frame. They do not dim yet.
    private var fresh = Set<Int>()
    /// How long each sound has not been heard, and how long it has to wait. Q12 seconds
    private var silences: [Int], rests: [Int]
    /// How many hits have followed each other, and the time since the last one.
    private(set) var hits = 0, sinceHit = 0
    /// Where Harry goes, and where he was on the last frame. Native Q12, X and Z
    private(set) var lead = SIMD2<Int>.zero
    private var lastPlace: SIMD2<Int>
    private(set) var events = [Event]()

    init(_ style: LightningStyle, harry: Vector, assets: LightningAssets) {
        self.style = style
        silences = assets.voices.map { _ in 4096 }
        rests = assets.voices.map(\.start)
        lastPlace = [harry.x, harry.z]
    }

    // MARK: - A frame

    /// func_800DB608. Strikes aim at where Harry will be.
    mutating func follow(_ harry: Vector, delta: Int, speed: Int) {
        events = []
        lead = [(harry.x - lastPlace.x) * speed / delta, (harry.z - lastPlace.y) * speed / delta]
        lastPlace = [harry.x, harry.z]
    }

    /// func_800DD6CC
    mutating func advance(_ scene: Scene, hands: (Int) -> Vector, random: inout CombatRandom) {
        runBolts(scene, hands: hands, random: &random)
        sinceHit += scene.delta
        for index in silences.indices { silences[index] += scene.delta }
        runSparks(scene)
    }

    /// func_800DC544
    private mutating func runBolts(_ scene: Scene, hands: (Int) -> Vector, random: inout CombatRandom) {
        for index in bolts.indices {
            guard var bolt = bolts[index] else { continue }
            guard bolt.isAlive else {
                bolts[index] = nil
                // func_800DD4CC
                if let joint = bolt.joint {
                    writhe(from: bolt.end, to: hands(joint), assets: scene.assets, random: &random)
                }
                continue
            }

            bolt.run()
            if bolt.reachesEnd() { scatter(at: bolt.end, assets: scene.assets, random: &random) }
            let hits = bolt.strike(scene.chest, isAhead: scene.isAhead)
            bolt.age(scene.delta)
            bolts[index] = bolt
            if hits { shock(scene, random: &random) }
        }
    }

    /// func_800DBC18, func_800DACFC and the sound.
    private mutating func shock(_ scene: Scene, random: inout CombatRandom) {
        hits = sinceHit > Self.combo ? 1 : hits + 1
        sinceHit = 0
        events.append(.shock(damage: style.damage >> min(hits - 1, 31)))
        let chest = scene.chest &<< 4
        flash(at: chest, size: LightningSpark.flashSize)
        scatter(at: chest, assets: scene.assets, random: &random)
        sound(style.shocks, at: scene.harry, assets: scene.assets, random: &random)
    }

    /// func_800D917C. A spark leaves its place on the frame that shows its last picture.
    private mutating func runSparks(_ scene: Scene) {
        let sprites = scene.assets.sprites
        pictures.removeAll(keepingCapacity: true)
        for index in sparks.indices {
            guard var spark = sparks[index] else { continue }

            if let picture = spark.advance(scene.delta, frames: sprites[spark.sprite].frames) {
                pictures.append(picture)
            }
            if !fresh.contains(index) { spark.dim() }
            sparks[index] = spark.isAlive ? spark : nil
        }
        fresh.removeAll()
    }

    // MARK: - New lightning

    /// func_800DD0EC. Lightning gathers in a hand.
    mutating func gather(
        at hand: Vector, joint: Int, assets: LightningAssets, random: inout CombatRandom
    ) {
        guard bolts.contains(where: { $0 == nil }) else { return }

        let pitch = random.rand16(.angle), yaw = random.rand16(.angle)
        let start = hand &+ Self.offset(Self.gatherRadius, pitch: pitch, yaw: yaw)
        add(.gather, .gather, from: start, to: hand, joint: joint, assets: assets, random: &random)
        sound([style.gathers], at: hand, assets: assets, random: &random)
    }

    /// func_800DD260
    mutating func writhe(
        from start: Vector, to goal: Vector, assets: LightningAssets, random: inout CombatRandom
    ) {
        add(.writhe, .writhe, from: start, to: goal, assets: assets, random: &random)
    }

    /// func_800DD464
    mutating func fall(from hand: Vector, assets: LightningAssets, random: inout CombatRandom) {
        add(.fall, .fall, from: hand, to: hand, assets: assets, random: &random)
    }

    /// func_800DD3D4 with func_800DD32C
    ///
    /// - Parameter chest: Native Q8.
    mutating func strike(
        from hand: Vector, at chest: Vector, assets: LightningAssets, random: inout CombatRandom
    ) {
        let goal = chest &<< 4 &+ [lead.x, 0, lead.y]
        guard add(.strike, .strike, from: hand, to: goal, assets: assets, random: &random) else { return }

        sound(style.strikes, at: hand, assets: assets, random: &random)
    }

    /// func_800DD090 and func_800DCDDC
    @discardableResult
    private mutating func add(
        _ kind: LightningBolt.Kind, _ form: LightningBolt.Form, from start: Vector, to goal: Vector,
        joint: Int? = nil, assets: LightningAssets, random: inout CombatRandom
    ) -> Bool {
        guard let index = bolts.firstIndex(where: { $0 == nil }) else { return false }

        let path = LightningPath(kind, form: form, from: start, to: goal, assets: assets, random: &random)
        bolts[index] = LightningBolt(path, form: form, joint: joint)
        return true
    }

    /// Math_RotMatrixXyz without a roll, for a way of one length.
    private static func offset(_ length: Int, pitch: Int, yaw: Int) -> Vector {
        let sine = CombatAngles.sine, sinY = sine(yaw), cosY = sine(yaw + 1024)
        return [
            (length * sinY) >> 12, (length * ((-sine(pitch) * cosY) >> 12)) >> 12,
            (length * ((sine(pitch + 1024) * cosY) >> 12)) >> 12,
        ]
    }

    // MARK: - Sparks

    /// func_800DAB18. A flash where lightning writhes.
    ///
    /// - Parameter size: Q12.
    mutating func flash(at point: Vector, size: Int) {
        add(LightningSpark(0, at: point, size: size, light: LightningSpark.flashLight, delay: 0))
    }

    /// func_800DAC04
    private mutating func scatter(at point: Vector, assets: LightningAssets, random: inout CombatRandom) {
        let count = random.rand16(.flash) & 0x50 != 0 ? 2 : 3
        for index in 0..<count {
            let kind = random.rand16(.flash) / Self.third, size = random.rand16(.flash) / Self.third
            add(
                LightningSpark(
                    kind + 1, at: point, size: assets.sparkSizes[size], light: LightningSpark.sparkLight,
                    delay: assets.sparkDelays[index]))
        }
    }

    /// func_800D905C
    private mutating func add(_ spark: LightningSpark) {
        guard let index = sparks.firstIndex(where: { $0 == nil }) else { return }

        sparks[index] = spark
        fresh.insert(index)
    }

    // MARK: - Sounds

    /// func_800DBAE8
    private mutating func sound(
        _ voices: [Int], at point: Vector, assets: LightningAssets, random: inout CombatRandom
    ) {
        for index in voices {
            let entry = assets.voices[index]
            guard rests[index] < silences[index], let cue = CombatCue(rawValue: entry.sound) else { continue }

            rests[index] = entry.rest + random.rand16(.voice) / (32767 / (entry.rest >> 3) + 1)
            silences[index] = 0
            events.append(.play(cue, at: point, volume: entry.volume))
        }
    }
}
