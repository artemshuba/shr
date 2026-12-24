import AtomicBase
import Metal
import SH1Rendering
import simd

/// The colors of the overcast sky and its fog.
///
/// The fog color of the original stays near the ground. The sky brightens above it, and the same sky lights the
/// street and reflects in it.
enum StreetAtmosphere {
    enum SkyError: Error { case noTexture }

    /// Weaker than the 1.65 of the plain Enhanced look, because the sky gives most of the light.
    private static let sunLight: Float = 1.5

    /// Scales the fog color near the ground, in linear light.
    private static let hazeLight: Float = 1.12
    /// How much brighter than the haze the sky is overhead.
    private static let zenithLight: Float = 5.5
    /// How much of the haze's light the road returns.
    private static let groundLight: Float = 0.35
    /// From the violet of the fog at 0 to ``daylight`` overhead at 1.
    private static let zenithNeutrality: Float = 0.6
    private static let daylight = SIMD3<Float>(0.95, 1, 1.08)
    /// How much brighter the sky is on the side of the sun, and darker on the other.
    private static let sunBias: Float = 0.35
    /// The sines of the angles from the horizon between which the haze turns into the sky. The game camera looks down,
    /// so the change begins below the horizon.
    private static let skyBand: ClosedRange<Float> = -0.35...0.75

    /// In metres. Harry stands in clear air, and the fog closes sooner behind him than in the plain Enhanced look.
    private static let fogStart: Float = 2.8
    private static let fogDensity: Float = 0.15

    /// In pixels. The sky is smooth.
    private static let cubeSize = 64

    /// What `StreetAir.metal` reads. Its sky repeats ``radiance(toward:)``.
    /// - Parameter dimming: `nil` for the light of the street.
    static func airParameters(under dimming: StreetDimming?) -> [SIMD4<Float>] {
        [
            SIMD4(haze * (dimming?.haze ?? .one), fogDensity * (dimming?.fogDensity ?? 1)),
            SIMD4(zenith * (dimming?.sky ?? .one), fogStart),
            SIMD4(sunSide.x, sunBias, sunSide.y, 0),
            SIMD4(skyBand.lowerBound, skyBand.upperBound, 0, 0),
        ]
    }

    /// The fog color of the original, in linear light.
    private static let haze: SIMD3<Float> = {
        let rgb = StreetScene.fogColor
        func linear(_ value: Float) -> Float { pow((value + 0.055) / 1.055, 2.4) }
        return SIMD3(linear(rgb.x), linear(rgb.y), linear(rgb.z)) * hazeLight
    }()

    private static let zenith: SIMD3<Float> = {
        let luminance = simd_dot(haze, [0.2126, 0.7152, 0.0722])
        return simd_mix(haze, daylight * luminance, SIMD3(repeating: zenithNeutrality)) * zenithLight
    }()

    private static let sunSide = simd_normalize(SIMD2(StreetScene.towardSun.x, StreetScene.towardSun.z))

    @MainActor static func sky(device: MTLDevice) throws -> StreetSky {
        // ``StreetAir`` draws the sky. A still without it keeps the flat fog all around.
        let color = Vector3(haze.x, haze.y, haze.z)
        let fog = RendererFogSettings(
            isEnabled: true, color: color, density: fogDensity, startDistance: fogStart, maxOpacity: 1)
        let air = StreetAir.material()
        return StreetSky(
            light: try skyTexture(device: device), background: color, fog: fog, sunLight: sunLight,
            screen: StreetAir.node(air),
            dim: { air.parameters = ShaderMaterialParameters(airParameters(under: $0)) })
    }

    /// The linear light that comes from `direction`, which is a unit vector.
    private static func radiance(toward direction: SIMD3<Float>) -> SIMD3<Float> {
        let side = simd_dot(SIMD2(direction.x, direction.z), sunSide)
        let height = simd_smoothstep(skyBand.lowerBound, skyBand.upperBound, direction.y)
        let sky = simd_mix(haze, zenith * (1 + sunBias * side), SIMD3(repeating: height))

        // What a surface receives from below comes from the road.
        return sky * (1 + (groundLight - 1) * simd_smoothstep(0, 0.5, -direction.y))
    }

    private static func skyTexture(device: MTLDevice) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.textureCubeDescriptor(
            pixelFormat: .rgba32Float, size: cubeSize, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw SkyError.noTexture
        }

        let bytesPerRow = cubeSize * MemoryLayout<SIMD4<Float>>.stride
        for face in 0..<6 {
            skyFace(face).withUnsafeBytes { pixels in
                guard let base = pixels.baseAddress else { return }
                texture.replace(
                    region: MTLRegionMake2D(0, 0, cubeSize, cubeSize), mipmapLevel: 0, slice: face,
                    withBytes: base, bytesPerRow: bytesPerRow, bytesPerImage: bytesPerRow * cubeSize)
            }
        }
        return texture
    }

    private static func skyFace(_ face: Int) -> [SIMD4<Float>] {
        func coordinate(_ pixel: Int) -> Float { (Float(pixel) + 0.5) / Float(cubeSize) * 2 - 1 }
        return (0..<cubeSize * cubeSize).map { index in
            let ray = direction(face, coordinate(index % cubeSize), coordinate(index / cubeSize))
            return SIMD4(radiance(toward: simd_normalize(ray)), 1)
        }
    }

    /// Metal's cube faces: +X, -X, +Y, -Y, +Z, -Z.
    private static func direction(_ face: Int, _ u: Float, _ v: Float) -> SIMD3<Float> {
        switch face {
        case 0: [1, -v, -u]
        case 1: [-1, -v, u]
        case 2: [u, 1, v]
        case 3: [u, -1, -v]
        case 4: [u, -v, 1]
        default: [-u, -v, -1]
        }
    }
}
