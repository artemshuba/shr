import AtomicBase
import Metal
import SH1Assets
import SH1Game
import SHCore
import simd

/// Shows the picture four times, each a pixel of the console away from its place, see `scene_soft_focus` in
/// SoftFocus.metal.
///
/// A shader cannot read the neighbours of a pixel in the picture that is being drawn. So the layer shows the picture
/// before, one update of the display late.
@MainActor
final class SoftFocusLayer {
    private static let id = "shr.softfocus"
    /// One picture is shown while the next one is kept.
    private static let pictures = 2
    /// The GPU drops what is left of a level after each halving of the four layers: 1/4, 1/8, 1/8 and 3/8 on average,
    /// of its 31 levels.
    private static let loss: Float = 0.875 / 31

    private let cover: ScreenCover
    private let material: ShaderMaterial
    private let renderer: MetalRenderer
    /// Both pictures with all samples of each. Exists only while a scene needs it.
    private var memory: (any MTLTexture)?
    /// Which picture is kept next.
    private var next = 0
    private var hasPicture = false

    /// Nil where a shader cannot read and write the same texture.
    init?(parent: Node, renderer: MetalRenderer) {
        guard AfterimageLayer.isSupported(by: renderer) else { return nil }

        self.renderer = renderer
        material = ShaderMaterial(
            shaderID: Self.id, fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        cover = ScreenCover(name: "Soft focus", parent: parent, material: material)
        ShaderWarmup.add([Self.id], to: parent)
    }

    static func register(on renderer: MetalRenderer) throws {
        guard AfterimageLayer.isSupported(by: renderer) else { return }

        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let source = try OpeningFog.source(
            header: header + "\n" + CombatPalette.kernel + CombatPalette.display, fragment: "SoftFocus",
            shaders: SurfaceShaders())
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "scene_soft_focus", library: library))
    }

    /// - Parameters:
    ///   - size: Of the picture, in pixels.
    ///   - brightness: What the brightness screen has added to every pixel, of 255. The original adds it afterwards. Nil
    ///     for a look that does not round colors.
    ///   - view: In the renderer's space.
    func update(isOn: Bool, size: SIMD2<Int>, brightness: Float?, view: CameraView) {
        guard isOn, prepare(size) else {
            clear()
            return
        }

        let height = Float(size.y), samples = Float(max(1, renderer.rasterSampleCount))
        material.parameters.vector0 = [height / PALCamera.squareLines, height / PALCamera.lines, samples, 0]
        material.parameters.vector1 = [
            Float(next), hasPicture ? 1 : 0, brightness == nil ? 0 : Self.loss, ScreenShade.black(brightness ?? 0) / 31,
        ]
        cover.place(before: view)
        next = (next + 1) % Self.pictures
        hasPicture = true
    }

    /// Makes room for the pictures. Returns whether there is any.
    private func prepare(_ size: SIMD2<Int>) -> Bool {
        if let memory, memory.width == size.x, memory.height == size.y { return true }

        clear()
        guard size.x > 0, size.y > 0 else { return false }

        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = .rgba8Unorm
        descriptor.width = size.x
        descriptor.height = size.y
        descriptor.arrayLength = max(1, renderer.rasterSampleCount) * Self.pictures
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        guard let texture = renderer.device.makeTexture(descriptor: descriptor) else { return false }

        texture.label = "Soft focus"
        memory = texture
        material.textures = [.external(ExternalTextureHandle(texture: texture), colorEncoding: .linear)]
        return true
    }

    private func clear() {
        cover.hide()
        hasPicture = false
        guard memory != nil else { return }

        memory = nil
        material.textures = []
    }
}
