import SHCore
import simd

/// The snowflakes around the camera. WeatherParticle_Update, Particle_Spawn and Particle_MovementUpdate, once per
/// picture. ``flakes`` moves them between two pictures.
struct SnowField: Sendable {
    /// SHR's picture is wider than the original's, so the snow reaches twice as far, as dense as in the original.
    private static let widening = 2
    /// Flakes for each one of the original.
    static let density = widening * widening
    /// Metres around the middle.
    static let reach = 5 * widening
    /// New flakes per picture.
    static let spawnLimit = 3 * density
    /// Q12 metres.
    private static let height = 6 * 4096
    /// A flake moves by four times its drift and by twice its speed per picture, in Q12 metres.
    private static let startSpeed = 100
    /// Pictures from the landing to the last one that shows the flake.
    private static let restSteps = 2...30
    /// The last step would leave nothing of the color.
    private static let fadeSteps: Float = 32
    /// Q12 metres. The original lets a flake sink into a curb of this height and draws it over the curb. Here it would
    /// be hidden, so it stops on top.
    private static let curb = 819
    /// With this many flakes of the original or fewer, the snow is turning into rain and new flakes fall faster.
    private static let thinSnow = StreetWeather.particleCount / 2
    private static let heavySpeeds = 5...1000
    /// The share of the wind that a flake takes on, from the heaviest to the lightest.
    private static let lightness: ClosedRange<Float> = 0.7...1.1
    /// The wind is given at the ground, which slows it. It gains this share up to the height where flakes start.
    private static let aloft: Float = 1
    /// WeatherParticle_SnowInit runs this many pictures before the first one.
    private static let warmUp = 150

    private struct Flake {
        var place: SIMD2<Float>
        var drift = SIMD2<Int>.zero
        var speed = SnowField.startSpeed
        /// Q12 metres.
        var height = SnowField.height
        /// `nil` in the air.
        var restStep: Int?
        let isHeavy: Bool
        /// The flake has just come to another place, so nothing leads there from the last picture.
        var jumped = false
    }

    /// Where the picture shows no snow.
    var walls = SnowWalls()
    private var slots = [Flake?](repeating: nil, count: StreetWeather.particleCount * density)
    private var last: [Flake?] = []
    private var view: WeatherView?
    private var random = CombatRandom()
    /// Pictures that have not passed yet, less than one.
    private var remainder = 0.0

    /// The flakes at the current time, one picture behind it.
    var flakes: [SnowFlake] {
        let fraction = Float(remainder)
        return zip(last, slots).compactMap { old, new in
            old.flatMap { flake(from: $0, to: new, at: fraction) }
        }
    }

    /// - Parameters:
    ///   - wind: Carries the flakes in the air. The original street has none.
    ///   - floor: The height of the ground at a renderer point.
    mutating func advance(
        seconds: Double, weather: StreetWeather, camera: CameraPose, wind: AirFlow? = nil,
        floor: (SIMD2<Float>) -> Float
    ) {
        if view == nil {
            for _ in 0..<Self.warmUp { step(weather, camera: camera, wind: wind, floor: floor) }
        }

        remainder += seconds * Double(StreetWeather.framesPerSecond)
        while remainder >= 1 {
            remainder -= 1
            step(weather, camera: camera, wind: wind, floor: floor)
        }
    }

    /// Advances one picture.
    mutating func step(
        _ weather: StreetWeather, camera: CameraPose, wind: AirFlow? = nil, floor: (SIMD2<Float>) -> Float
    ) {
        let now = WeatherView(camera), scatters = now.jumped(from: view ?? now)
        view = now
        last = slots
        let count = min(weather.flakes * Self.density, slots.count)
        for index in count..<slots.count { slots[index] = nil }

        // Every flake passes its last draw on to the next one.
        var shared = random.rand16(.spawn)
        var spawned = 0
        for index in 0..<count {
            guard var flake = slots[index] else {
                guard spawned < Self.spawnLimit else { continue }

                spawned += 1
                slots[index] = Flake(
                    place: now.randomPlace(reach: Self.reach, shared: shared, random: &random),
                    isHeavy: weather.flakes <= Self.thinSnow)
                continue
            }

            flake.jumped = false
            if let step = flake.restStep {
                flake.restStep = step + 1
                let isOver = step >= Self.restSteps.upperBound || now.isOutside(flake.place, reach: Self.reach)
                slots[index] = isOver ? nil : flake
                continue
            }

            if flake.isHeavy {
                hurry(&flake, among: weather.flakes)
            } else {
                shared = sway(&flake, shared: shared)
            }
            // The original counts Z the other way.
            flake.place += SIMD2(Float(flake.drift.x), -Float(flake.drift.y)) * 4 / 4096
            if let wind { flake.place += Self.drift(of: index, at: flake.height, in: wind(flake.place)) }
            flake.height -= (flake.speed >> 1) * 4
            if now.isOutside(flake.place, reach: Self.reach) {
                flake.jumped = true
                flake.place =
                    scatters
                    ? now.randomPlace(reach: Self.reach, shared: shared, random: &random) : now.mirrored(flake.place)
            }
            Self.land(&flake, on: floor)
            slots[index] = flake
        }
    }

    /// The flake wanders sideways and falls a little faster with each picture.
    /// - Returns: The draw for the next flake.
    private mutating func sway(_ flake: inout Flake, shared: Int) -> Int {
        flake.drift.x += shared % 15 - 7
        let draw = random.rand16(.spawn)
        flake.drift.y += draw % 15 - 7
        flake.speed += draw % 5 - 1
        return draw
    }

    /// Thinning snow falls straight down.
    private mutating func hurry(_ flake: inout Flake, among count: Int) {
        let speed = flake.speed + 12 - (count >> 4) + random.rand16(.spawn) % 5 - 2
        flake.speed = min(max(speed, Self.heavySpeeds.lowerBound), Self.heavySpeeds.upperBound)
    }

    /// How far the wind carries a flake in one picture. Equal flakes would move like a sheet.
    private static func drift(of index: Int, at height: Int, in flow: SIMD2<Float>) -> SIMD2<Float> {
        let share = (Float(index) * 0.618_034).truncatingRemainder(dividingBy: 1)
        let weight = lightness.lowerBound + (lightness.upperBound - lightness.lowerBound) * share
        let gain = 1 + aloft * Float(max(0, height)) / Float(Self.height)
        return flow * weight * gain / Float(StreetWeather.framesPerSecond)
    }

    private static func land(_ flake: inout Flake, on floor: (SIMD2<Float>) -> Float) {
        guard flake.height <= curb else { return }

        let ground = Int((floor(flake.place) * 4096).rounded())
        guard flake.height <= ground else { return }

        flake.height = ground
        flake.restStep = restSteps.lowerBound
    }

    private func flake(from old: Flake, to new: Flake?, at fraction: Float) -> SnowFlake? {
        if let step = old.restStep {
            return SnowFlake(
                point: point(old.place, Float(old.height)), brightness: 1 - (Float(step) + fraction) / Self.fadeSteps)
        }
        guard let new else { return nil }

        // Ground that is higher than the flake was takes it up at once.
        let height = Float(new.height > old.height ? new.height : old.height)
        let place = new.jumped ? new.place : simd_mix(old.place, new.place, SIMD2(repeating: fraction))
        let landed = new.restStep.map { 1 - Float($0) / Self.fadeSteps } ?? 1
        return SnowFlake(
            point: point(place, height + (Float(new.height) - height) * fraction),
            brightness: 1 + (landed - 1) * fraction)
    }

    /// Particle_BoundaryClamp moves a flake only in the picture. It falls and lands where it is.
    private func point(_ place: SIMD2<Float>, _ height: Float) -> SIMD3<Float> {
        let native = CombatSpace.native([place.x, height / 4096, place.y])
        let shown = walls.place(of: [native.x, native.z], height: native.y)
        guard shown != [native.x, native.z] else { return [place.x, height / 4096, place.y] }

        return CombatSpace.world([shown.x, native.y, shown.y])
    }
}
