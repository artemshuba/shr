import Foundation

/// The change from snow to rain in the second alley room: sharedFunc_800D0B18_0_s00(6) and the particle counts,
/// splash size and sound level that follow from it.
package struct StreetWeather: Equatable, Sendable {
    /// WEATHER_PARTICLE_COUNT_MAX. The map starts with all of them as snow.
    package static let particleCount = 300
    /// The original counts these steps per picture.
    static let framesPerSecond = 30

    /// The change takes 512 pictures, one Q12 angle unit each.
    private static let changeFrames = 512
    /// The sum of the drops of all pictures at which splashes double in size, and the highest it goes.
    private static let splashSteps = (27_000, 135_000)
    /// The level of sound 1360 follows the number of drops in these steps.
    private static let soundStep = 15
    private static let fullVolume = 127

    /// SPU attack rate 0x48 with an exponential rise: three quarters of the level, then the rest four times slower.
    private static let attack = (rise: 10.2, rest: 13.6)
    private static let attackKnee = 0.75

    package private(set) var drops = 0
    package private(set) var flakes = particleCount
    /// Splashes grow by a share of `1 << splashShift` Q12 metres per picture.
    package private(set) var splashShift = 3

    private var isRaining = false
    private var frame = 0
    private var remainder = 0
    private var dropSum = 0
    private var soundCount = 0
    private var soundFrames = 0

    /// The share of the next picture that has passed.
    var pictureFraction: Float { Float(remainder) / 4096 }
    /// The volume of the looping rain, up to 1.
    package var rainVolume: Float {
        guard soundCount > 0 else { return 0 }

        // Sfx_WithFalloffAndPitchPlay without distance, then Sd_SfxAttributesUpdate at the table volume of 127.
        let attenuation = 254 - soundCount / 4
        let level = Self.fullVolume - Self.fullVolume * attenuation / 255
        return Float(level) / Float(Self.fullVolume) * envelope
    }

    private var envelope: Float {
        let time = Double(soundFrames) / Double(Self.framesPerSecond)
        let rise = min(1, time / Self.attack.rise) * Self.attackKnee
        let rest = min(1, max(0, time - Self.attack.rise) / Self.attack.rest) * (1 - Self.attackKnee)
        return Float(rise + rest)
    }

    package init() {}

    mutating func startRain() { isRaining = true }

    /// - Parameters:
    ///   - raw: Elapsed Q12 seconds. Zero while a message holds the world.
    ///   - picture: Runs after each new picture.
    mutating func advance(raw: Int, picture: (StreetWeather) -> Void = { _ in }) {
        guard isRaining else { return }

        remainder += raw * Self.framesPerSecond
        while remainder >= 4096 {
            remainder -= 4096
            step()
            picture(self)
        }
    }

    private mutating func step() {
        updateSound()
        frame = min(frame + 1, Self.changeFrames)
        // Both sines run through a quarter turn while the counter runs through an eighth.
        let angle = Double(frame) / Double(Self.changeFrames) * .pi / 2
        drops = Self.count(-cos(angle))
        flakes = Self.count(-sin(angle))

        splashShift = dropSum < Self.splashSteps.0 ? 3 : dropSum < Self.splashSteps.1 ? 4 : 5
        dropSum = min(dropSum + drops, Self.splashSteps.1)
    }

    /// Both kinds of particles have half the buffer to themselves twice. The Q12 product rounds down.
    private static func count(_ sine: Double) -> Int {
        let half = particleCount / 2
        return 2 * (half + ((Int((sine * 4096).rounded()) * half) >> 12))
    }

    /// Particle_SoundUpdate reads the counts of the last picture.
    private mutating func updateSound() {
        if soundCount > 0 { soundFrames += 1 }
        if drops - soundCount > Self.soundStep { soundCount += Self.soundStep }
    }
}
