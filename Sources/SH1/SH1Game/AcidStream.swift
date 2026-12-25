import SHCore
import SH1Assets
import simd

/// A stream of acid in the air, Particle_AcidSpawn and sharedFunc_800CB1B0 in acid.c. Native Q12.
package struct AcidStream: Equatable, Sendable {
    /// Whose acid it is, by WEAPON_ATTACK. Every other number of D_800C4418 is the same in both maps.
    enum Kind: Int, Sendable {
        case floatstinger = 60, twinfeeler = 62

        /// Q12 metres a second.
        func speed(on difficulty: CombatDifficulty) -> Int {
            switch self {
            case .floatstinger: difficulty == .hard ? 22528 : 15360
            case .twinfeeler: difficulty == .hard ? 20480 : 14336
            }
        }
    }

    /// One of its pictures.
    package struct Drop: Equatable, Sendable {
        /// Native Q12.
        let position: SIMD3<Int>
        /// Half of a side, metres.
        package let radius: Float
        /// In 1/128 of the picture.
        package let brightness: Int
        /// Which of the four pictures of a drop.
        package let picture: Int

        package var point: SIMD3<Float> { position.rendered }
    }

    /// What it runs into on its way.
    enum Obstacle { case harry(SIMD3<Float>), other }

    enum Event: Equatable {
        case none
        /// It has reached Harry at a point.
        case burns(SIMD3<Int>)
        /// It has hit something else.
        case splashes
        case ends
    }

    /// What it costs Harry.
    static let damage = 10 * 4096
    /// D_800C4418, seconds and metres.
    private static let life = 24576, length = 2252, count = 18
    /// Half of a side at the head and at the tail, Q12 metres.
    private static let headSize = 819, tailSize = 409
    /// Of the head, less a step for each drop behind it.
    private static let brightness = 128
    private static let full = 4096
    /// How far from the middle of the original's picture a drop still counts, pixels.
    private static let screen = SIMD2<Float>(200, 160)

    let kind: Kind
    /// Whose slot threw it.
    let owner: Int
    /// Native Q12.
    private(set) var position: SIMD3<Int>
    private let yaw, pitch, speed: Int
    /// What is left of its time and of its strength, Q12.
    private var time = Self.life, strength = Self.full
    private var hasHit = false
    /// What the last update draws.
    package private(set) var drops = [Drop]()

    init(_ kind: Kind, from start: SIMD3<Int>, to end: SIMD3<Int>, owner: Int, difficulty: CombatDifficulty) {
        self.kind = kind
        self.owner = owner
        position = start
        speed = kind.speed(on: difficulty)
        let way = end &- start, flat = SIMD2(way.x, way.z) &>> 6
        yaw = CombatAngles.angle(way.x, way.z)
        pitch = CombatAngles.angle(way.y, CombatRoot.whole(flat.x * flat.x + flat.y * flat.y) << 6)
    }

    /// Draws it where it is and then moves it on.
    /// - Parameters:
    ///   - light: The light at a point, in 1/128.
    ///   - floor: The height under a point.
    ///   - trace: The first thing between two points, for the whole length of the stream.
    mutating func advance(
        _ delta: Int, light: (SIMD3<Int>) -> Int, camera: CameraView, floor: (SIMD2<Int>) -> Int,
        trace: (_ from: SIMD3<Int>, _ way: SIMD3<Int>) -> Obstacle?
    ) -> Event {
        drops.removeAll(keepingCapacity: true)
        guard time > 0, strength > 0 else { return .ends }

        let (tail, isDark) = draw(light: light, camera: camera)
        let step = (delta * (hasHit ? speed >> 2 : speed)) >> 12
        position &+= Self.offset(step, yaw: yaw, pitch: pitch)
        let way = tail &- position, obstacle = trace(position, way), end = position &+ way
        time = max(time - delta, 0)
        if hasHit {
            strength = max(strength - delta << 2, 0)
            return isDark ? .ends : .none
        }

        guard obstacle != nil || floor([end.x, end.z]) < position.y else { return isDark ? .ends : .none }

        hasHit = true
        // The original forgets a stream without light after this, so its spray still comes.
        if isDark { time = 0 }
        if case .harry(let point) = obstacle { return .burns(ParticlePoint(particle: point)) }
        return .splashes
    }

    /// The drops from the head back. The stream grows out of the mouth.
    /// - Returns: Where the last one is, and whether one of them has no light.
    private mutating func draw(light: (SIMD3<Int>) -> Int, camera: CameraView) -> (tail: SIMD3<Int>, isDark: Bool) {
        let flown = min((speed * (Self.life - time)) >> 12, Self.length)
        let count = (Self.count - 1) * flown / Self.length + 1
        var tail = position, isDark = false
        for index in 0..<count {
            let distance = index * Self.length / Self.count
            tail = position &+ Self.offset(distance, yaw: yaw + 2048, pitch: -pitch)
            guard Self.sees(tail.rendered, camera) else { continue }

            // A short stream has the thin end already.
            let place = index + Self.count - count
            var level = Self.brightness - (place << 7) / (Self.count + 1)
            level = (level * light(tail)) >> 8
            if time < Self.life >> 1 { level = level * time / (Self.life >> 1) }
            level = (level * strength) >> 12
            isDark = isDark || level == 0

            let size = (Self.headSize * (Self.count - place) + Self.tailSize * place) / Self.count
            drops.append(
                Drop(
                    position: tail, radius: GroanerMovement.metres(size), brightness: level, picture: index & 3))
        }
        return (tail, isDark)
    }

    private static func offset(_ distance: Int, yaw: Int, pitch: Int) -> SIMD3<Int> {
        let way = GroanerMovement.offset((distance * CombatAngles.sine(pitch + 1024)) >> 12, along: yaw)
        return [way.x, (distance * CombatAngles.sine(pitch)) >> 12, way.y]
    }

    private static func sees(_ point: SIMD3<Float>, _ camera: CameraView) -> Bool {
        let ray = point - camera.eye, depth = simd_dot(ray, camera.forward)
        guard depth > 0 else { return false }

        let place = SIMD2(simd_dot(ray, camera.right), simd_dot(ray, camera.up)) / depth * PALCamera.projection
        return abs(place.x) <= screen.x && abs(place.y) <= screen.y
    }
}
