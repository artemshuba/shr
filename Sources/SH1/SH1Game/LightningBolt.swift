import SH1Assets

/// One bolt, `s_800F3DAC` in the decompilation. It is laid out at once. Then its head runs along it,
/// and after half of its life its tail follows.
struct LightningBolt: Sendable {
    enum Kind: Int, Sendable {
        /// From a hand to a point around the boss and down to the ground.
        case fall = 2
        /// From the air into a hand. Another one starts where it ends.
        case gather
        /// Writhes at a hand.
        case writhe
        /// A ``fall`` that has reached the ground.
        case landed
        /// Rises from a hand and comes down on Harry.
        case strike
    }

    /// What a kind looks like and how it moves.
    struct Form: Sendable {
        /// The length of a segment and the width of the picture on it, Q12.
        let length: Int
        /// Q12 seconds
        let life: Int
        /// How far it turns from one segment to the next at most, 4096 units a turn.
        let turn: Int

        static let fall = Form(length: 1024, life: 6144, turn: 227)
        static let gather = Form(length: 1228, life: 4096, turn: 170)
        static let writhe = Form(length: 491, life: 2048, turn: 512)
        static let strike = Form(length: 2457, life: 8192, turn: 512)
    }

    struct Segment: Sendable {
        /// Where it begins, native Q8, and the way it points.
        let bone: CombatBone
        /// How far the picture is turned around the way, 4096 units a turn.
        let roll: Int
        /// How bright it is, 8 bits. It fades with every frame that shows it.
        var light = LightningBolt.brightness
    }

    static let brightness = 192, fade = 8
    static let mostSegments = 29
    /// The head runs this many segments in half of a life.
    private static let pace = 30
    /// 0.9 in Q12, the half width of the picture for its width.
    private static let spread = 3686
    /// 0.36 m² in Q12, how close to Harry's chest a segment has to begin.
    private static let reach = 1472

    private(set) var kind: Kind
    let form: Form
    private(set) var segments: [Segment]
    private(set) var timer: Int
    /// How many segments it has.
    private(set) var count: Int
    /// The segments from its tail to its head are in sight.
    private(set) var tail = 0, head = 0
    /// Whether it has hit Harry, and whether sparks have flown where it ends.
    private(set) var hasHit = false, hasSparked = false
    /// The joint of the hand that a ``Kind/gather`` runs to.
    let joint: Int?

    /// Whether anything of it is left.
    var isAlive: Bool { timer > 0 || tail != count }
    /// Whether sparks fly from its end when it gets there.
    var sparks: Bool { kind != .gather && kind != .writhe }
    /// Where the last segment begins, native Q12.
    var end: SIMD3<Int> { segments[max(0, count - 1)].bone.offset &<< 4 }
    /// The segments that the picture shows. Each joins the ends of the one before it.
    var shown: Range<Int> { min(tail + 1, head)..<head }
    private var radius: Int { (form.length * Self.spread) >> 12 }

    init(_ path: LightningPath, form: Form, joint: Int? = nil) {
        kind = path.kind
        self.form = form
        segments = path.segments
        count = path.count
        timer = form.life
        self.joint = joint
    }

    /// What there is to see of a bolt that a function of the map moves.
    init(_ bolt: MapEffects.Bolt) {
        kind = .landed
        form = Form(length: bolt.width, life: 0, turn: 0)
        segments = bolt.segments.map { Segment(bone: $0.bone, roll: $0.roll, light: $0.light) }
        count = segments.count
        head = count
        timer = 0
        joint = nil
    }

    /// func_800DC3EC
    mutating func run() {
        let half = form.life / 2
        head = min(count, (form.life - timer) * Self.pace / half)
        if timer < half { tail = max(0, min(count, (half - timer) * Self.pace / half)) }
    }

    /// func_800DC49C. True once, when its head reaches its end.
    mutating func reachesEnd() -> Bool {
        guard sparks, !hasSparked, count == head else { return false }

        hasSparked = true
        return true
    }

    /// func_800DBD94. Whether it has hit Harry on this frame. It ends there then.
    ///
    /// - Parameters:
    ///   - chest: Native Q8.
    ///   - isAhead: Whether a point is in front of the camera, native Q8.
    mutating func strike(_ chest: SIMD3<Int>, isAhead: (SIMD3<Int>) -> Bool) -> Bool {
        var hits = false, last = head, index = tail + 1
        var wasAhead = isInSight(tail, isAhead: isAhead)
        while index < last {
            if !hasHit && touches(chest, at: index) {
                hasHit = true
                hits = true
                last = index + 1
                count = last
                head = last
            }

            let isAhead = isInSight(index, isAhead: isAhead)
            if isAhead && wasAhead && segments[index].light > 0 { segments[index].light -= Self.fade }
            wasAhead = isAhead
            index += 1
        }
        return hits
    }

    mutating func age(_ delta: Int) { timer -= delta }

    /// func_800DBCA4
    private func touches(_ chest: SIMD3<Int>, at index: Int) -> Bool {
        let way = chest &- segments[index].bone.offset
        return (way.x * way.x) >> 4 + (way.y * way.y) >> 4 + (way.z * way.z) >> 4 <= Self.reach
    }

    private func isInSight(_ index: Int, isAhead: (SIMD3<Int>) -> Bool) -> Bool {
        let ends = ends(of: index)
        return isAhead(ends.0) && isAhead(ends.1)
    }

    /// The two points that the picture hangs on, native Q8. They are a quarter turn apart, not half a turn.
    func ends(of index: Int) -> (SIMD3<Int>, SIMD3<Int>) {
        let segment = segments[min(index, segments.count - 1)]
        func point(_ angle: Int) -> SIMD3<Int> {
            segment.bone.point([
                ((CombatAngles.sine(angle) * radius) >> 12) >> 4,
                ((CombatAngles.sine(angle + 1024) * radius) >> 12) >> 4, 0,
            ])
        }
        return (point(segment.roll), point(segment.roll + 1024))
    }
}
