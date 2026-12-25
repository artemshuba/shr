/// A drop of the Split Head's drool in the air, or what is left of it on the floor. Particle_DroolUpdate, native Q12.
package struct DroolDrop: Equatable, Sendable {
    /// Q12 seconds until a splat is gone, and until it has the size of ``size``.
    private static let life = 19648, spread = 2456
    /// The light of a splat falls by one for each of these times, Q12 seconds over 16.
    private static let fade = 1228
    /// Metres a second squared that the way aside loses.
    private static let drag = 2048
    /// It is drawn within this distance of Harry, the sum along both axes. Q12
    private static let range = 20 * 4096
    /// A drop is this wide to each side, Q8. Half of its length is this and one more for each eighth of a turn that
    /// the camera looks up from its feet.
    private static let width = 4, length = 7, eighth = 512
    /// The smallest radius of a splat, Q8.
    private static let leastRadius = 8

    /// Native Q12.
    package private(set) var position: SIMD3<Int>
    /// One of sixteen orientations of the picture.
    package let pattern: Int
    /// Q8
    let size: Int
    private var fall = 0, speed: Int
    private let heading: Int
    private var isLanded = false
    /// Whether the picture shows it on the floor. That begins with the update after the landing.
    package private(set) var isFlat = false
    /// Q12 seconds since it has landed, for the picture and for the next update.
    private var sample = 0, time = 0

    init(_ drop: SplitHeadDrool.Drop, random: inout CombatRandom) {
        func scatter(_ value: Int, _ shift: Int) -> Int { (value + (random.rand16(.drop) & 63) - shift) * 16 }
        let x = scatter(drop.point.x, 32), y = scatter(drop.point.y, 0), z = scatter(drop.point.z, 32)
        position = [x, y, z]
        speed = drop.speed
        heading = drop.heading
        size = 16 + (random.rand16(.drop) & 31)
        pattern = random.rand16(.drop) & 15
    }

    package var point: SIMD3<Float> { position.rendered }
    /// The pictures of the blood stains serve for the drool too, in another palette.
    package var tile: CombatTile {
        guard isFlat else { return CombatTile(kind: .stain, column: 0, row: 0, orientation: 0, intensity: 0) }

        return CombatTile(
            kind: .stain, column: pattern & 8 == 0 ? 1 : 0, row: min(sample / Self.spread, 7),
            orientation: pattern & 7, intensity: 0)
    }

    /// Half of the width and of the height, in metres. A splat has the second one along the floor.
    /// - Parameter pitch: Of the camera, 1024 for straight up.
    package func extent(pitch: Int) -> SIMD2<Float> {
        guard isFlat else {
            return SIMD2(Float(Self.width), Float((pitch + 1024) / Self.eighth + Self.length)) / 256
        }

        return SIMD2(repeating: Float(min(size, sample * size / Self.spread + Self.leastRadius)) / 256)
    }

    /// How bright it is of 255, in this much light of 128.
    package func brightness(light: Int) -> Int {
        guard isFlat else { return min((light * 0x31) >> 5, 0xc4) }

        let strength = max(255 - (sample * 16) / Self.fade, 0)
        return min(strength, (strength * light) >> 7)
    }

    enum Event { case none, lands, ends }

    mutating func advance(_ step: CombatStep, surface: (SIMD2<Int>) -> BloodSurface) -> Event {
        sample = time
        isFlat = isLanded
        if isLanded {
            time += step.delta
            return time > Self.life ? .ends : .none
        }

        position.y += (step.delta * fall) >> 12
        let way = GroanerMovement.offset(speed, along: heading)
        position &+= [(step.delta * way.x) >> 12, 0, (step.delta * way.y) >> 12]
        fall += step.gravityQ12 >> 1
        speed = max(0, speed - ((step.delta * Self.drag) >> 12))

        let floor = surface([position.x, position.z]).height
        guard floor < position.y || position.y > 0 else { return .none }

        position.y = min(floor, 0)
        isLanded = true
        return .lands
    }

    func isVisible(from player: SIMD3<Float>) -> Bool {
        let harry = ParticlePoint(particle: player)
        return abs(harry.x - position.x) + abs(harry.z - position.z) <= Self.range
    }
}
