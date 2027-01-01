import AtomicBase
import Metal
import SHCore
import simd

/// Darkens the finished picture while another place loads, tints it for a scene or fades it, see `screen_shade` in
/// Shade.metal.
@MainActor
final class ScreenShade {
    private static let id = "shr.shade"

    private let cover: ScreenCover
    private let material: ShaderMaterial

    /// - Parameter isLast: Whether it lies over every other layer.
    init(parent: Node, isLast: Bool = false) {
        material = ShaderMaterial(
            shaderID: Self.id, fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        cover =
            isLast
            ? ScreenCover(name: "Fade", parent: parent, material: material, distance: ScreenCover.lastDistance)
            : ScreenCover(name: "Shade", parent: parent, material: material)
        ShaderWarmup.add([Self.id], to: parent)
    }

    static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let source = try OpeningFog.source(
            header: header + "\n" + CombatPalette.kernel + CombatPalette.display, fragment: "Shade",
            shaders: SurfaceShaders())
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "screen_shade", library: library))
    }

    /// The level of black behind the brightness screen, of 31.
    static func black(_ brightness: Float) -> Float { (max(0, brightness - 4) / 8).rounded(.down) }

    /// - Parameters:
    ///   - levels: How many of its 31 levels red, green and blue lose.
    ///   - brightness: What the brightness screen adds to every pixel afterwards, of 255. Nothing gets darker than it.
    ///   - view: In the renderer's space.
    func update(levels: SIMD3<Int>, brightness: Float = 0, view: CameraView) {
        guard levels != .zero else {
            cover.hide()
            return
        }

        cover.place(before: view)
        material.parameters.vector0 = SIMD4(SIMD3<Float>(levels), Self.black(brightness))
    }

    /// Screen_FadeUpdate takes the same amount from every pixel, so the dark parts of the picture are gone long before
    /// the bright ones.
    ///
    /// - Parameters:
    ///   - blackness: From 0 to 1.
    ///   - view: In the renderer's space.
    func fade(_ blackness: Float, view: CameraView) {
        guard blackness > 0 else {
            cover.hide()
            return
        }

        cover.place(before: view)
        material.parameters.vector1.x = blackness
    }
}
