import SHCore
import simd

/// The raindrops around the camera. WeatherParticle_Update, Particle_Spawn and Particle_MovementUpdate, once per
/// picture. ``drops(at:)`` moves them between two pictures.
struct RainField: Sendable {
    /// Metres ahead of the camera, and the reach around that point as |x| + |z|.
    private static let lead: Float = 3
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
    /// Particle_CameraMovedCheck. A camera that jumps further than this in one picture scatters the drops anew.
    private static let jump: (distance: Float, angle: Float) = (10_000 / 4096, .pi / 4)

    private enum Phase: Equatable {
        case falling(speed: Int, height: Int, tail: Int)
        case splash(step: Int, floor: Float)
    }

    private struct Drop {
        var place: SIMD2<Float>
        var phase: Phase
        /// The drop has just come to another place, so nothing leads there from the last picture.
        var jumped = false
    }

    private struct View {
        let eye: SIMD2<Float>
        let yaw: Float

        var center: SIMD2<Float> { eye + SIMD2(sin(yaw), -cos(yaw)) * RainField.lead }

        init(_ camera: CameraPose) {
            eye = [camera.position.x, camera.position.z]
            yaw = camera.yaw
        }

        func jumped(from last: View) -> Bool {
            simd_distance(center, last.center) > RainField.jump.distance
                || abs((yaw - last.yaw).wrapped) > RainField.jump.angle
        }
    }

    /// The drops share one buffer with the snowflakes, which take its front.
    private var slots = [Drop?](repeating: nil, count: StreetWeather.particleCount)
    private var last: [Drop?] = []
    private var view: View?
    private var random = CombatRandom()

    /// Advances one picture.
    /// - Parameter floor: The height of the ground at a renderer point.
    mutating func step(_ weather: StreetWeather, camera: CameraPose, floor: (SIMD2<Float>) -> Float) {
        let now = View(camera), before = view ?? now
        view = now
        last = slots
        let flakes = min(weather.flakes, slots.count)
        for index in 0..<flakes { slots[index] = nil }

        // All new places of a picture share one of their two draws.
        let shared = random.rand16(.spawn)
        let scatters = now.jumped(from: before)
        // The drops stand still in the world, but turn around the camera together with their middle.
        let sweep = (now.center - before.center) - (now.eye - before.eye)
        var spawned = 0
        for index in flakes..<min(flakes + weather.drops, slots.count) {
            guard var drop = slots[index] else {
                guard spawned < Self.spawnLimit else { continue }

                spawned += 1
                slots[index] = spawn(around: now.center, shared: shared)
                continue
            }

            drop.jumped = false
            switch drop.phase {
            case .falling(let speed, let height, _):
                drop.place += sweep
                if Self.isOutside(drop.place - now.center) {
                    drop.jumped = true
                    // The other side of the middle, unless the camera itself has jumped.
                    drop.place = scatters ? place(around: now.center, shared: shared) : 2 * now.center - drop.place
                }

                let faster = speed + Self.acceleration, lower = height - 4 * faster
                drop.phase =
                    lower > 0
                    ? .falling(speed: faster, height: lower, tail: height + speed)
                    : .splash(step: Self.splashSteps.lowerBound, floor: floor(drop.place))
                slots[index] = drop
            case .splash(let step, let floor):
                drop.phase = .splash(step: step + 1, floor: floor)
                let isOver = step >= Self.splashSteps.upperBound || Self.isOutside(drop.place - now.center)
                slots[index] = isOver ? nil : drop
            }
        }
    }

    /// - Parameter fraction: The share of the way from the last picture but one to the last.
    func drops(at fraction: Float) -> [RainDrop] {
        zip(last, slots).compactMap { old, new in
            old.flatMap { Self.drop(from: $0, to: new, at: fraction) }
        }
    }

    private static func isOutside(_ offset: SIMD2<Float>) -> Bool {
        abs(offset.x) + abs(offset.y) > Float(reach)
    }

    private static func drop(from old: Drop, to new: Drop?, at fraction: Float) -> RainDrop? {
        switch (old.phase, new?.phase) {
        case (.falling(_, let height, let tail), .falling(_, let nextHeight, let nextTail)?):
            guard let new else { return nil }

            let place = new.jumped ? new.place : simd_mix(old.place, new.place, SIMD2(repeating: fraction))
            return .falling(
                from: point(place, mix(tail, nextTail, fraction)), to: point(place, mix(height, nextHeight, fraction)))
        case (.falling(_, let height, let tail), .splash(_, let floor)?):
            guard let new else { return nil }

            // The rest of the way down.
            let ground = Int(floor * 4096)
            return .falling(
                from: point(new.place, mix(tail, height, fraction)), to: point(new.place, mix(height, ground, fraction))
            )
        case (.splash(let step, let floor), _):
            return .splash(
                at: [old.place.x, floor, old.place.y],
                step: min(Float(step) + fraction, Float(splashSteps.upperBound)))
        case (.falling, nil):
            return nil
        }
    }

    private static func point(_ place: SIMD2<Float>, _ height: Float) -> SIMD3<Float> {
        [place.x, height, place.y]
    }

    /// Metres between two Q12 heights.
    private static func mix(_ a: Int, _ b: Int, _ fraction: Float) -> Float {
        (Float(a) + Float(b - a) * fraction) / 4096
    }

    private mutating func spawn(around center: SIMD2<Float>, shared: Int) -> Drop {
        let height = Self.height - random.rand16(.spawn) % 3 * 4096
        return Drop(
            place: place(around: center, shared: shared),
            phase: .falling(speed: Self.startSpeed, height: height, tail: Self.height))
    }

    /// Particle_PositionRandomize. The sum of two draws favors the middle of the reach.
    private mutating func place(around center: SIMD2<Float>, shared: Int) -> SIMD2<Float> {
        let reach = Self.reach * 4096
        let x = shared % reach + random.rand16(.spawn) % reach - reach
        let depth = reach - abs(x)
        guard depth > 0 else { return center + SIMD2(Float(x) / 4096, 0) }

        let z = shared % depth + random.rand16(.spawn) % depth - depth
        return center + SIMD2(Float(x), -Float(z)) / 4096
    }
}
