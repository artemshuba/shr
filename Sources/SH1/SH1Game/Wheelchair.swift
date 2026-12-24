import SH1Assets
import SHCore
import simd

/// The wheelchair on its side at the end of the alley. Its upper wheel never stops. Map_WorldObjectsInit and
/// Map_WorldObjectsUpdate of MAP0_S00.
package struct Wheelchair: Sendable {
    package static let position = SIMD3<Float>(-268.32, 0.44, -245.72)
    /// How the axle lies, in radians.
    private static let lean = ViewAngles(yaw: -115 * .pi / 180, pitch: 43 * .pi / 180)
    /// The two sectors of 40 metres that have the wheel.
    private static let low = SIMD2<Float>(-280, -280), high = SIMD2<Float>(-240, -200)
    /// The slowest turn, and a random part that changes with every picture. 4096 units make a turn, per second.
    private static let slowest = 1024, jitter = 0x1ff
    private static let framesPerSecond = 30
    /// Sound 1358 at Q8(0.25), silent from this many metres on.
    private static let volume = 64
    private static let range: Float = 8

    /// Whether Harry is close enough for the map to have the wheel.
    package private(set) var isPresent = false
    /// Whether Harry has been here. The sound of the street has stopped since.
    private(set) var hasStarted = false
    package private(set) var isRemoved = false
    /// The part of a turn so far, in units with 12 fractional bits.
    private var turn = 0
    private var speed = 0
    private var remainder = 0
    private var random = CombatRandom()

    /// Turns the scene's axes into those of the wheel.
    package var rotation: simd_quatf {
        let roll = -Float(turn) / 4096 * .pi / 2048
        return ViewAngles(yaw: Self.lean.yaw, pitch: Self.lean.pitch, roll: roll).rotation
    }

    /// The nightmare takes the wheel away for good.
    mutating func remove() {
        isPresent = false
        isRemoved = true
    }

    /// - Parameter raw: Elapsed Q12 seconds. Zero while a message holds the world.
    mutating func update(raw: Int, player: SIMD2<Float>) {
        isPresent = !isRemoved && all(player .>= Self.low) && all(player .< Self.high)
        guard isPresent else { return }

        hasStarted = true
        remainder += raw * Self.framesPerSecond
        if remainder >= 4096 || speed == 0 {
            remainder %= 4096
            speed = Self.slowest + random.rand16() & Self.jitter
        }
        turn = (turn + raw * speed) % (4096 * 4096)
    }

    func mix(player: SIMD3<Float>, camera: CameraPose) -> CombatMix? {
        guard isPresent else { return nil }

        return CombatMix(
            loopAt: Self.position, volume: Self.volume, range: Self.range, player: player, camera: camera)
    }
}
