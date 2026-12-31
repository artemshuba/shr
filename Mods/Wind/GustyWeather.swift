import AtomicEnvironment
import Foundation
import simd

/// A light wind that comes in soft puffs, with a stronger gust now and then.
struct GustyWeather {
    /// Metres per second of the breeze that always blows, and how much its puffs add and take.
    private static let breeze: Float = 1.25, gustiness: Float = 0.75
    /// What a gust adds at its peak.
    private static let strength: ClosedRange<Float> = 0.9...2.4
    /// Half the length of a gust in metres, and how fast it passes in metres per second.
    private static let radius: ClosedRange<Float> = 9...15, travel: ClosedRange<Float> = 4...6
    /// Seconds before the first gust and between two of them.
    private static let first: Float = 2, pause: ClosedRange<Float> = 6...22
    /// Metres before and behind the camera where a gust begins and ends.
    private static let reach: Float = 24
    /// The street runs along Z. The wind follows it, as between any two rows of houses, up to this angle in radians.
    private static let spread: Float = 0.6
    /// The chance that a gust brings a new direction, and the seconds in which the wind turns.
    private static let turning: Float = 0.4, turnTime: Float = 5
    /// Seconds. A longer gap between two frames counts as this.
    private static let longestStep = 0.1

    private var air: WindField
    /// The direction before the last turn, and the share of ``air`` in the wind.
    private var former: WindField
    private var share: Float = 1
    /// Seconds until the next gust. Runs only while there is none.
    private var wait = first
    private var clock: Double?
    private var random = LitterRandom(state: 1510)

    init() {
        air = WindField(direction: [0.3, 1], speed: Self.breeze, gustiness: Self.gustiness)
        former = air
    }

    /// The velocity of the air at x and z in metres per second.
    func velocity(at place: SIMD2<Float>) -> SIMD2<Float> {
        let flow = air.velocity(at: place)
        return share < 1 ? simd_mix(former.velocity(at: place), flow, .init(repeating: share)) : flow
    }

    /// - Parameters:
    ///   - time: The clock of the game in seconds. It can start over.
    ///   - place: The camera, as x and z.
    mutating func advance(to time: Double, around place: SIMD2<Float>) {
        let elapsed = Float(clock.map { min(max(0, time - $0), Self.longestStep) } ?? 0)
        clock = time
        guard elapsed > 0 else { return }

        air.advance(by: elapsed)
        former.advance(by: elapsed)
        share = min(1, share + elapsed / Self.turnTime)
        wait -= elapsed
        // Also ends a gust that a cut of the camera has left behind.
        let isBusy = air.gust.map { abs($0.crest - simd_dot(place, air.direction)) < Self.reach + $0.radius + 1 }
        if isBusy != true, wait <= 0 { blow(around: place) }
    }

    private mutating func blow(around place: SIMD2<Float>) {
        if share == 1, random.next() < Self.turning {
            former = air
            share = 0
            let turn = random.next(-Self.spread...Self.spread), back: Float = random.next() < 0.5 ? -1 : 1
            air = WindField(
                direction: [sin(turn), cos(turn) * back], speed: Self.breeze, gustiness: Self.gustiness)
        }

        // Squared, so that most gusts are weak.
        let force = random.next(), radius = random.next(Self.radius)
        air.launchGust(
            at: place - air.direction * (Self.reach + radius),
            strength: Self.strength.lowerBound
                + (Self.strength.upperBound - Self.strength.lowerBound) * force * force,
            radius: radius, travelSpeed: random.next(Self.travel))
        wait = random.next(Self.pause)
    }
}
