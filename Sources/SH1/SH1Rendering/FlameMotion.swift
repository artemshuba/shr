import Foundation
import SH1Game
import simd

/// The calm lighter of Dynamic and Enhanced, where the flame casts shadows. The sprite of the original jumps thirty
/// times a second, and every jump would shake the shadows of the whole street.
///
/// The light keeps its place at Harry's side while his hand swings, and changes only its strength, slowly.
struct FlameMotion {
    /// From the flame to the light in Harry's own space, in metres: above and in front of the hand. Inside the hand
    /// the light would leave its fingers black.
    private static let lightOffset = SIMD3<Float>(0, 0.06, -0.1)
    /// Seconds until the light has followed the hand about two thirds of the way. A step takes about as long.
    private static let settling: Float = 0.6
    /// The same for the tilt of the flame.
    private static let leanSettling: Float = 0.15
    /// Metres that the tip stays behind for each metre per second, and at most.
    private static let drag: Float = 0.022
    private static let longestLean: Float = 0.035
    /// A longer pause, or a move that no step explains, starts over. In seconds and metres.
    private static let longestStep: Float = 0.25
    private static let longestMove: Float = 0.5
    /// Turns per second and share of the strength. The rates have no common beat, so the flicker never repeats.
    private static let waves: [(rate: Double, share: Float)] = [(0.73, 0.025), (1.91, 0.02), (3.17, 0.01)]

    /// Where the light is, in the renderer's space.
    private(set) var light: SIMD3<Float>?
    /// Where the flame is, in the renderer's space.
    private(set) var flame: SIMD3<Float>?
    /// How far the tip of the flame is from upright, in metres.
    private(set) var lean = SIMD3<Float>.zero
    /// The strength of the light around 1.
    private(set) var brightness: Float = 1

    /// The light in Harry's own space, so that it turns and walks with him at once.
    private var held = SIMD3<Float>.zero
    private var time = 0.0

    /// - Parameters:
    ///   - hand: The flame in Harry's own space, or nil while none burns.
    ///   - placement: From Harry's own space to the renderer's.
    ///   - time: The clock of the scene, in seconds. It stands still in a pause.
    mutating func follow(_ hand: SIMD3<Float>?, placement: simd_float4x4, time: Double) {
        guard let hand else {
            self = FlameMotion()
            return
        }

        let next = Self.apply(placement, to: hand)
        let step = Float(time - self.time)
        if let flame, (0...Self.longestStep).contains(step), simd_distance(flame, next) < Self.longestMove {
            if step > 0 { advance(step, hand: hand, moved: next - flame) }
        } else {
            held = hand
            lean = .zero
        }

        flame = next
        light = Self.apply(placement, to: held + Self.lightOffset)
        brightness = 1 + Self.waves.reduce(0) { $0 + $1.share * Float(sin(time * $1.rate * 2 * .pi)) }
        self.time = time
    }

    private mutating func advance(_ seconds: Float, hand: SIMD3<Float>, moved: SIMD3<Float>) {
        held += (hand - held) * (1 - exp(-seconds / Self.settling))

        var target = -moved / seconds * Self.drag
        target.y = 0
        let length = simd_length(target)
        if length > Self.longestLean { target *= Self.longestLean / length }
        lean += (target - lean) * (1 - exp(-seconds / Self.leanSettling))
    }

    private static func apply(_ placement: simd_float4x4, to point: SIMD3<Float>) -> SIMD3<Float> {
        let moved = placement * SIMD4(point, 1)
        return SIMD3(moved.x, moved.y, moved.z)
    }
}
