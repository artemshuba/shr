import SH1Assets
import SHCore
import simd

/// Harry runs through the black while a new game or a saved one loads: GameBoot_LoadScreen_PlayerRun.
///
/// He stays where he is, and so does the camera. The picture before shows through as a trail behind him, see
/// ``trailLevels``.
package struct LoadingRun: Sendable {
    /// Where a point of his is in the picture.
    package struct Place {
        /// Pixels of the original from the middle of the picture, with Y down.
        package let point: SIMD2<Float>
        /// Metres.
        package let depth: Float
    }

    /// The size of the picture.
    package static let columns = Int(PALCamera.width), rows = Int(PALCamera.height)
    /// Screen_BackgroundMotionBlur draws the last picture at 127/128 on every second vertical blank. The console drops
    /// the fraction, so each of its 31 levels becomes the one below.
    package static let trailLevels = 25.0
    /// `worldLightIntensity` of WORLD_ENV_PRESETS[0], as the chip takes it: 128 keeps the color of a texture.
    package static let light: Float = 147
    /// How long he runs at least, in seconds: all of his steps once. The drive of the console takes longer than that.
    package static let shortest = Double(keys.count) / keyRate

    /// The keys of his run, and how many of them pass in a second. The last one leads back to the first.
    private static let keys = 26...44, keyRate = 8.0
    /// How much of the black goes away in a second: `g_ScreenFadeTimestep`.
    private static let brightening = 0.8
    /// His feet are lower than the ground, in metres.
    private static let feet: Float = -0.2
    /// What the camera looks at, and where it stands: this far behind him and this far to his side.
    private static let target = SIMD3<Float>(0, 0.6, 0)
    private static let eyeHeight: Float = 1, distance: Float = 2, side: Float = .pi / 8
    private static let view = CameraView(
        CameraPose(from: [sin(side) * distance, eyeHeight, cos(side) * distance], to: target))

    /// Since the first picture.
    private(set) var seconds = 0.0

    package init() {}

    /// Whether he has made all of his steps.
    package var isLongEnough: Bool { seconds >= Self.shortest }
    /// How much of the light is still missing, from 0 to 1. The chip takes it off every color.
    package var blackness: Double { max(0, 1 - seconds * Self.brightening) }

    package var sample: PoseSample {
        let key = (seconds * Self.keyRate).truncatingRemainder(dividingBy: Double(Self.keys.count))
        let first = Self.keys.lowerBound + Int(key)
        return PoseSample(
            frame: first, next: first == Self.keys.upperBound ? Self.keys.lowerBound : first + 1,
            fraction: Float(key - key.rounded(.down)))
    }

    /// The hands that he has with a weapon, by the numbers of his model: Gfx_PlayerHeldItemAttach.
    package static func hands(with weapon: Weapon?) -> Set<Int> {
        switch weapon {
        case .handgun, .shotgun, .rifle: [17, 21]
        case .pipe, .knife, .axe, .hammer, .katana, .chainsaw, .drill: [18, 20]
        case .blaster, nil: [18, 19]
        }
    }

    package mutating func advance(seconds: Double) { self.seconds += seconds }

    /// - Parameters:
    ///   - point: In the space of his model, in metres with Y up.
    ///   - height: Of the model's origin over his feet.
    package static func place(of point: SIMD3<Float>, height: Float) -> Place {
        let place = view.place(of: point + [0, feet + height, 0])
        return Place(point: SIMD2(place.x, -place.y) * PALCamera.projection / place.z, depth: place.z)
    }
}
