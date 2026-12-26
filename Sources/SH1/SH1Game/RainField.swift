import SH1Assets
import SHCore
import simd

/// The raindrops around the camera. WeatherParticle_Update, Particle_Spawn and Particle_MovementUpdate, once per
/// picture. ``drops(at:)`` moves them between two pictures.
struct RainField: Sendable {
    /// Metres around the middle of the weather.
    private static let reach = 6
    /// Drops start at this height, or up to two metres lower.
    private static let height = 6 * 4096
    /// New drops per picture.
    private static let spawnLimit = 10
    /// Q12 metres per picture. A drop moves by four times its speed after raising it.
    private static let startSpeed = 150
    private static let acceleration = 30
    /// Pictures from the first splash to the last.
    private static let splashSteps = 2...16
    /// WeatherParticle_SnowInit runs this many pictures before the first one, and lets one drop or two more fall in
    /// each.
    private static let warmUp = 150

    /// FloorType_5, with rings of its own in MAP4_S02 only. They last until this picture.
    private static let water = 5
    private static let rippleSteps = 2...24
    /// FloorType_11: a drop that meets it becomes a streak instead of a splash.
    private static let wetSurface = 11
    /// Pictures from the first one of a streak to the last.
    private static let streakSteps = 2...48
    /// Until this one a streak keeps its place in the world.
    private static let lastStill = 31
    /// In Q12 metres: a streak where it begins, and once it runs down.
    private static let stillLength = 96, runningLength = 128
    /// What a running streak gains per picture, in Q12 metres.
    private static let runningAcceleration = 4

    private enum Phase: Equatable {
        case falling(speed: Int, height: Int, tail: Int)
        case splash(step: Int, floor: Float)
        case ripple(step: Int, floor: Float)
        case streak(step: Int, speed: Int, height: Int, tail: Int)
    }

    /// What only some of the maps do with their rain.
    struct Manner: OptionSet {
        /// Streaks run down in the end: sharedFunc_800D0690_1_s03.
        static let runningStreaks = Self(rawValue: 1)
        /// ``water`` has its own rings.
        static let ripples = Self(rawValue: 2)

        let rawValue: Int

        init(rawValue: Int) { self.rawValue = rawValue }

        init(_ location: Location) {
            self =
                switch location {
                case .otherSchoolRoof: .runningStreaks
                case .otherTown: [.runningStreaks, .ripples]
                default: []
                }
        }
    }

    /// What lies under a drop: how high it is in metres, and its `e_FloorType`.
    typealias Ground = (height: Float, material: Int)

    private struct Drop {
        var place: SIMD2<Float>
        var phase: Phase
        /// Whether the last drop with the same place in the buffer has met water. The original forgets to clear the
        /// floor there, and draws the new drop darker than what is behind it.
        var isDark = false
        /// The drop has just come to another place, so nothing leads there from the last picture.
        var jumped = false

        func falling(from: SIMD3<Float>, to: SIMD3<Float>) -> RainDrop {
            isDark ? .darkFalling(from: from, to: to) : .falling(from: from, to: to)
        }
    }

    /// The drops share one buffer with the snowflakes, which take its front.
    private var slots = [Drop?](repeating: nil, count: StreetWeather.particleCount)
    private var last: [Drop?] = []
    private var view: WeatherView?
    private var random = CombatRandom()
    /// Whether it has rained before Harry comes.
    private var isUnderWay: Bool
    /// The places in the buffer whose last drop has met water.
    private var isWet = [Bool](repeating: false, count: StreetWeather.particleCount)
    private let manner: Manner
    /// No drop appears behind it.
    private let wall: SnowWall?

    /// - Parameter isUnderWay: Whether it has rained before Harry comes.
    init(isUnderWay: Bool = false, manner: Manner = [], wall: SnowWall? = nil) {
        self.isUnderWay = isUnderWay
        self.manner = manner
        self.wall = wall
    }

    /// Advances one picture.
    /// - Parameter ground: What is at a renderer point.
    mutating func step(_ weather: StreetWeather, camera: CameraPose, ground: (SIMD2<Float>) -> Ground) {
        if isUnderWay {
            isUnderWay = false
            for picture in 1...Self.warmUp {
                let share = weather.drops * picture / Self.warmUp
                step(drops: share, flakes: 0, camera: camera) { _ in (0, 0) }
            }
        }
        step(drops: weather.drops, flakes: weather.flakes, camera: camera, ground: ground)
    }

    private mutating func step(
        drops: Int, flakes: Int, camera: CameraPose, ground: (SIMD2<Float>) -> Ground
    ) {
        let now = WeatherView(camera), before = view ?? now
        view = now
        last = slots
        let flakes = min(flakes, slots.count)
        for index in 0..<flakes { slots[index] = nil }

        // All new places of a picture share one of their two draws.
        let shared = random.rand16(.spawn)
        let scatters = now.jumped(from: before)
        // The drops stand still in the world, but turn around the camera together with their middle.
        let sweep = (now.center - before.center) - (now.eye - before.eye)
        var spawned = 0
        for index in flakes..<min(flakes + drops, slots.count) {
            guard var drop = slots[index] else {
                guard spawned < Self.spawnLimit else { continue }

                spawned += 1
                slots[index] = spawn(in: now, shared: shared, isDark: isWet[index])
                continue
            }

            drop.jumped = false
            switch drop.phase {
            case .falling(let speed, let height, _):
                drop.place += sweep
                if now.isOutside(drop.place, reach: Self.reach) {
                    drop.jumped = true
                    // The other side of the middle, unless the camera itself has jumped.
                    drop.place =
                        scatters
                        ? now.randomPlace(reach: Self.reach, shared: shared, random: &random)
                        : now.mirrored(drop.place)
                }

                let faster = speed + Self.acceleration, lower = height - 4 * faster
                if lower > 0 {
                    drop.phase = .falling(speed: faster, height: lower, tail: height + speed)
                } else {
                    let floor = ground(drop.place)
                    drop.phase = landing(on: floor)
                    isWet[index] = manner.contains(.ripples) && floor.material == Self.water
                }
                slots[index] = drop
            case .splash(let step, let floor):
                drop.phase = .splash(step: step + 1, floor: floor)
                let isOver = step >= Self.splashSteps.upperBound || now.isOutside(drop.place, reach: Self.reach)
                slots[index] = isOver ? nil : drop
            case .ripple(let step, let floor):
                drop.phase = .ripple(step: step + 1, floor: floor)
                let isOver = step >= Self.rippleSteps.upperBound || now.isOutside(drop.place, reach: Self.reach)
                slots[index] = isOver ? nil : drop
            case let .streak(step, speed, height, _):
                let isStill = step < Self.lastStill
                drop.phase = .streak(step: step + 1, speed: speed, height: height, tail: height + Self.stillLength)
                if !isStill && manner.contains(.runningStreaks) {
                    let faster = speed + Self.runningAcceleration, lower = height - 4 * faster
                    drop.phase = .streak(
                        step: step + 1, speed: faster, height: lower, tail: lower + Self.runningLength)
                } else if !isStill {
                    // The original forgets it then, and it goes with the camera.
                    drop.place += now.center - before.center
                }
                let isOver = step >= Self.streakSteps.upperBound || now.isOutside(drop.place, reach: Self.reach)
                slots[index] = isOver ? nil : drop
            }
        }

        guard let wall else { return }

        for index in slots.indices where slots[index].map({ wall.hides(Self.native($0.place)) }) == true {
            slots[index] = nil
        }
    }

    private func landing(on ground: Ground) -> Phase {
        if ground.material == Self.water && manner.contains(.ripples) {
            return .ripple(step: Self.rippleSteps.lowerBound, floor: ground.height)
        }
        guard ground.material == Self.wetSurface else {
            return .splash(step: Self.splashSteps.lowerBound, floor: ground.height)
        }

        let height = Int((ground.height * 4096).rounded())
        return .streak(step: Self.streakSteps.lowerBound, speed: 0, height: height, tail: height + Self.stillLength)
    }

    /// A renderer point in the original's space, Q12.
    private static func native(_ place: SIMD2<Float>) -> SIMD2<Int> {
        [Int((place.x * 4096).rounded()), Int((-place.y * 4096).rounded())]
    }

    /// - Parameter fraction: The share of the way from the last picture but one to the last.
    func drops(at fraction: Float) -> [RainDrop] {
        zip(last, slots).compactMap { old, new in
            old.flatMap { Self.drop(from: $0, to: new, at: fraction) }
        }
    }

    private static func drop(from old: Drop, to new: Drop?, at fraction: Float) -> RainDrop? {
        switch (old.phase, new?.phase) {
        case (.falling(_, let height, let tail), .falling(_, let nextHeight, let nextTail)?):
            guard let new else { return nil }

            let place = new.jumped ? new.place : simd_mix(old.place, new.place, SIMD2(repeating: fraction))
            return old.falling(
                from: point(place, mix(tail, nextTail, fraction)), to: point(place, mix(height, nextHeight, fraction)))
        case (.falling(let speed, let height, let tail), .splash(_, let floor)?),
            (.falling(let speed, let height, let tail), .ripple(_, let floor)?):
            guard let new else { return nil }

            let end = landingHeight(from: height, speed: speed, ground: Int(floor * 4096))
            return old.falling(
                from: point(new.place, mix(tail, height, fraction)), to: point(new.place, mix(height, end, fraction)))
        case (.falling(let speed, let height, let tail), .streak(_, _, let ground, _)?):
            guard let new else { return nil }

            let end = landingHeight(from: height, speed: speed, ground: ground)
            return old.falling(
                from: point(new.place, mix(tail, height, fraction)), to: point(new.place, mix(height, end, fraction)))
        case let (.streak(step, _, height, tail), next):
            guard case .streak(_, _, let nextHeight, let nextTail)? = next, let new else {
                return .streak(
                    from: point(old.place, Float(tail) / 4096), to: point(old.place, Float(height) / 4096), step: step)
            }

            let place = simd_mix(old.place, new.place, SIMD2(repeating: fraction))
            return .streak(
                from: point(place, mix(tail, nextTail, fraction)), to: point(place, mix(height, nextHeight, fraction)),
                step: step)
        case (.splash(let step, let floor), _):
            return .splash(
                at: [old.place.x, floor, old.place.y],
                step: min(Float(step) + fraction, Float(splashSteps.upperBound)))
        case (.ripple(let step, let floor), _):
            return .ripple(
                at: [old.place.x, floor, old.place.y],
                step: min(Float(step) + fraction, Float(rippleSteps.upperBound)))
        case (.falling, nil):
            return nil
        }
    }

    /// Where the last way down of a drop ends. The original ends it at the height of zero, wherever the ground is, so a
    /// drop over a lower one goes no further than in any other picture.
    private static func landingHeight(from height: Int, speed: Int, ground: Int) -> Int {
        min(height, max(ground, height - 4 * (speed + acceleration)))
    }

    private static func point(_ place: SIMD2<Float>, _ height: Float) -> SIMD3<Float> {
        [place.x, height, place.y]
    }

    /// Metres between two Q12 heights.
    private static func mix(_ a: Int, _ b: Int, _ fraction: Float) -> Float {
        (Float(a) + Float(b - a) * fraction) / 4096
    }

    private mutating func spawn(in view: WeatherView, shared: Int, isDark: Bool) -> Drop {
        let height = Self.height - random.rand16(.spawn) % 3 * 4096
        return Drop(
            place: view.randomPlace(reach: Self.reach, shared: shared, random: &random),
            phase: .falling(speed: Self.startSpeed, height: height, tail: Self.height), isDark: isDark)
    }
}
