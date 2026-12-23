import Foundation
import SH1Assets
import simd

/// The sprites of shLensFlareEffect_Draw around the flashlight, in the original's screen.
///
/// The screen's origin is its middle, with Y down. A pixel is 1/255 of the picture's height.
struct LensFlare {
    /// Where a sprite stands in the picture's depth.
    enum Layer: Equatable {
        /// Over everything.
        case front
        /// At the lamp, or so many metres behind it.
        case lamp(behind: Float)
    }

    struct Sprite {
        let picture: LensFlareAtlas.Picture
        let layer: Layer
        /// In 1/128 of the texture.
        let color: SIMD3<Float>
        var subtracts = false
        /// Top left, top right, bottom left and bottom right of the picture.
        let corners: [SIMD2<Float>]
    }

    /// The lamp as the camera sees it, right, down and away, WorldEnvRender_LightScreenInfoGet.
    struct View {
        /// GsScreenWidth and GsScreenHeight, halved.
        private static let halfScreen = SIMD2<Float>(160, 128)
        /// shLensFlareEffect_Draw gives up this far beyond the edges.
        private static let margin: Float = 512
        /// A lamp that turns away further than this from the camera has no visible center.
        private static let facing = Float(75) * .pi / 180

        let screen: SIMD2<Float>
        /// In 1/256 m.
        let depth: Float
        /// The way to which the beam leans on the screen.
        let lean: SIMD2<Float>
        /// Between the line of sight and the beam. A beam into the camera has 180 degrees.
        let angle: Float

        var isNearScreen: Bool { all(simd_abs(screen) .<= Self.halfScreen + Self.margin) }
        var canShowCenter: Bool { all(simd_abs(screen) .<= Self.halfScreen) && angle >= Self.facing }

        /// - Parameter projection: The distance of the screen in pixels.
        init?(lamp: SIMD3<Float>, beam: SIMD3<Float>, projection: Float) {
            depth = lamp.z * 256
            guard depth > projection / 2 else { return nil }

            screen = SIMD2(lamp.x, lamp.y) / lamp.z * projection
            let sight = simd_normalize(lamp), axis = simd_cross(sight, beam)
            angle = acos(min(1, max(-1, simd_dot(sight, beam))))
            let across = SIMD2(axis.y, -axis.x), length = simd_length(across)
            lean = length > 0 ? across / length : .zero
        }

        /// shLensFlareMakeEffectTargetRate.
        func target(intensity: Float) -> Float {
            let distance = Self.curve([4, 1.3, 0.9, 0.7, 0.5, 0.35, 0.2], at: depth, from: 204, to: 3328)
            let turn = Self.curve(
                [0.15, 0.2, 0.25, 0.3, 0.35, 0.5, 1.3], at: angle * 180 / .pi, from: 75, to: 167)
            return min(turn * intensity * distance, 1.5)
        }

        /// vwOresenHokan, a line through evenly spaced points.
        private static func curve(_ values: [Float], at x: Float, from low: Float, to high: Float) -> Float {
            let place = min(1, max(0, (x - low) / (high - low))) * Float(values.count - 1)
            let index = min(Int(place), values.count - 2)
            return values[index] + (values[index + 1] - values[index]) * (place - Float(index))
        }
    }

    /// The original brings the strength halfway to its target on every PAL frame.
    private static let frameRate: Float = 25
    /// The angles of the streaks in degrees.
    private static let streaks: [Float] = [
        -175, -168, -130, -115, -60, -50, -15, -2, 5, 35, 40, 60, 110, 142, 147, 155,
    ]
    private static let streak: [SIMD2<Float>] = [[-4, 0], [43, -47], [43, 47], [90, 0]]
    /// Seven steps of the ordering table.
    private static let behind: Float = 7 / 32

    private(set) var strength: Float

    /// shLensFlareDraw.
    mutating func update(_ view: View, intensity: Float, centerVisible: Bool, cut: Bool, seconds: Float) {
        guard !cut else {
            strength = 0
            return
        }

        let target = centerVisible ? view.target(intensity: intensity) : 0
        strength += (target - strength) * (1 - pow(0.5, max(0, seconds) * Self.frameRate))
        // Half of the last unit is nothing in Q12.
        if target == 0, strength < 1 / 4096 { strength = 0 }
    }

    /// In the order they are drawn: the ordering table turns the order of the packets around.
    func sprites(_ view: View, centerVisible: Bool) -> [Sprite] {
        guard view.isNearScreen else { return [] }

        let size = (strength + 3) / 4, tilt = view.lean * sin(view.angle)
        let layer: Layer =
            centerVisible ? .front : .lamp(behind: view.angle > .pi / 2 ? 0 : Self.behind)
        func square(_ center: SIMD2<Float>, _ half: Float) -> [SIMD2<Float>] {
            [[-half, -half], [half, -half], [-half, half], [half, half]].map { center + $0 }
        }

        var sprites = [
            Sprite(
                picture: .glow, layer: layer, color: SIMD3(repeating: 40 * size),
                corners: square(view.screen + tilt * 5, 30 * size)),
            Sprite(picture: .glow, layer: layer, color: SIMD3(repeating: 16), corners: square(view.screen, 11)),
            Sprite(
                picture: .glow, layer: .front, color: SIMD3(repeating: 48 * min(2 * strength, 1)),
                corners: square(view.screen + tilt * 18, 48 * size)),
        ]
        guard strength > 0 else { return sprites.reversed() }

        sprites += streaks(view)
        sprites += [
            Sprite(
                picture: .ring, layer: .front, color: strength * [32, 48, 32],
                corners: square(view.screen * 0.2, 16 * size)),
            Sprite(
                picture: .ring, layer: .front, color: strength * [56, 38, 24],
                corners: square(view.screen * -0.3, 28 * size)),
            // Takes the green out of the middle.
            Sprite(
                picture: .glow, layer: .front, color: strength * [64, 24, 94], subtracts: true,
                corners: square(view.screen, 10)),
        ]
        return sprites.reversed()
    }

    /// They turn and flicker as the lamp crosses the screen.
    private func streaks(_ view: View) -> [Sprite] {
        // 4096 units of the original make a turn.
        let unit = Float.pi / 2048, place = view.screen.x + view.screen.y
        let turn = -view.angle / 2 + place * 4 * unit + .pi / 3
        let flicker = (view.depth * 4 + place * 16) * unit
        return Self.streaks.map { degrees in
            let angle = degrees * .pi / 180 + turn, way = SIMD2(cos(angle), sin(angle))
            let lean = simd_dot(way, view.lean) + 1.7
            let light = min(lean * (cos(angle * 12 + flicker) + 1) / 2, 1.5)
            return Sprite(
                picture: .streak, layer: .front, color: SIMD3(repeating: 64 * strength * light),
                corners: Self.streak.map {
                    view.screen + SIMD2($0.x * way.x - $0.y * way.y, $0.x * way.y + $0.y * way.x)
                })
        }
    }
}
