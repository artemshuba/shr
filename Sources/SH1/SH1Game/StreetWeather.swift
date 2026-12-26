import Foundation
import SH1Assets

/// How much snow and rain falls, with the splash size and the sound level that follow from it. It stays the same in a
/// room, but for the second alley room, where the snow turns into rain: sharedFunc_800D0B18_0_s00(6).
package struct StreetWeather: Equatable, Sendable {
    /// WEATHER_PARTICLE_COUNT_MAX. Heavy snow and heavy rain have all of them, and the light ones half.
    package static let particleCount = 300
    /// The original counts these steps per picture.
    static let framesPerSecond = 30

    /// The change takes 512 pictures, one Q12 angle unit each.
    private static let changeFrames = 512
    /// The sum of the drops of all pictures at which splashes double in size, and the highest it goes.
    private static let splashSteps = (27_000, 135_000)
    /// The level of sound 1360 follows the number of drops in these steps.
    private static let soundStep = 15
    private static let quietest = 254
    /// New flakes per picture. The light snow is the only one with fewer.
    private static let lightSpawns = 1, usualSpawns = 3

    package private(set) var drops: Int
    package private(set) var flakes: Int
    /// Splashes grow by a share of `1 << splashShift` Q12 metres per picture.
    package private(set) var splashShift = 3

    /// How many new flakes of the original fall per picture.
    let snowSpawns: Int
    private var isRaining = false
    private var frame = 0
    private var remainder = 0
    private var dropSum = 0
    private var soundCount = 0

    /// The share of the next picture that has passed.
    var pictureFraction: Float { Float(remainder) / 4096 }
    /// The Q8 attenuation of the looping rain, or nil while it is silent.
    ///
    /// The first picture starts sound 1360 at full volume, and its envelope rises from silence.
    /// Each later one calls Sfx_WithFalloffAndPitchPlay, whose falloff of zero adds no distance.
    package private(set) var rainAttenuation: Int?

    /// Whether the snow is turning into rain.
    var isChanging: Bool { isRaining && frame < Self.changeFrames }

    /// Particle_EnvironmentSet and WeatherParticle_SnowInit. The original knows no wind in the maps that SHR gives
    /// their weather, and lets nothing fall then.
    package init(_ kind: MapClimate.Weather = .heavySnow) {
        let count: (drops: Int, flakes: Int) =
            switch kind {
            case .lightSnow: (0, Self.particleCount / 2)
            case .heavySnow: (0, Self.particleCount)
            case .lightRain: (Self.particleCount / 2, 0)
            case .heavyRain: (Self.particleCount, 0)
            case .none, .lightWindySnow, .heavyWindySnow: (0, 0)
            }
        drops = count.drops
        flakes = count.flakes
        snowSpawns = kind == .lightSnow ? Self.lightSpawns : Self.usualSpawns

        // Rain that falls from the start has the largest splashes and its full sound.
        guard drops > 0 else { return }

        soundCount = drops
        dropSum = Self.splashSteps.1
        splashShift = Self.splashShift(after: dropSum)
    }

    /// From snow to rain.
    mutating func startRain() { isRaining = true }

    /// - Parameters:
    ///   - raw: Elapsed Q12 seconds. Zero while a message holds the world.
    ///   - picture: Runs after each new picture.
    mutating func advance(raw: Int, picture: (StreetWeather) -> Void = { _ in }) {
        guard isRaining || drops > 0 else { return }

        remainder += raw * Self.framesPerSecond
        while remainder >= 4096 {
            remainder -= 4096
            step()
            picture(self)
        }
    }

    private mutating func step() {
        updateSound()
        if isRaining { change() }
        splashShift = Self.splashShift(after: dropSum)
        dropSum = min(dropSum + drops, Self.splashSteps.1)
    }

    private mutating func change() {
        frame = min(frame + 1, Self.changeFrames)
        // Both sines run through a quarter turn while the counter runs through an eighth.
        let angle = Double(frame) / Double(Self.changeFrames) * .pi / 2
        drops = Self.count(-cos(angle))
        flakes = Self.count(-sin(angle))
    }

    private static func splashShift(after sum: Int) -> Int {
        sum < splashSteps.0 ? 3 : sum < splashSteps.1 ? 4 : 5
    }

    /// Both kinds of particles have half the buffer to themselves twice. The Q12 product rounds down.
    private static func count(_ sine: Double) -> Int {
        let half = particleCount / 2
        return 2 * (half + ((Int((sine * 4096).rounded()) * half) >> 12))
    }

    /// Particle_SoundUpdate reads the counts of the last picture.
    private mutating func updateSound() {
        let level = soundCount / 4
        if drops - soundCount > Self.soundStep { soundCount += Self.soundStep }
        guard soundCount > 0 else { return }

        rainAttenuation = rainAttenuation == nil ? 0 : Self.quietest - level
    }
}
