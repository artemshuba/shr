import AtomicBase
import Metal
import SH1Assets
import SHCore
import simd

/// Lays the last picture over half of the new one, see `scene_afterimage` in Afterimage.metal.
@MainActor
final class AfterimageLayer {
    private static let id = "shr.afterimage"
    /// How long the original shows a picture, in seconds.
    private static let span = 1.0 / 25
    /// The ordering table mixes the two pictures half and half.
    private static let share: Float = 0.5
    /// What the lighthouse leaves of the last picture. func_800D2364 of MAP6_S02 draws it with a color of 112, where
    /// 128 keeps it as it is.
    private static let faintShare = share * 112 / 128
    /// What a pixel loses when the chip mixes two pictures, from 0 to 1. It drops the rest of the halved sum, and a color
    /// has 31 steps, so that is a quarter of a step on the average. The trail repeats it: a picture that stands still
    /// ends half a step darker.
    private static let loss: Float = 0.25 / 31

    private let cover: ScreenCover
    private let material: ShaderMaterial
    private let renderer: MetalRenderer
    /// What the last picture was. Exists only while the scene needs it.
    private var history: (any MTLTexture)?
    /// When the picture in the history was on the screen.
    private var time = 0.0
    private var hasPicture = false
    /// Whether the history has room for the picture of ``Afterimage/keeps`` behind the last one.
    private var hasKept = false

    /// Nil where a shader cannot read and write the same texture.
    init?(parent: Node, renderer: MetalRenderer) {
        guard Self.isSupported(by: renderer) else { return nil }

        self.renderer = renderer
        material = ShaderMaterial(
            shaderID: Self.id, fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        cover = ScreenCover(name: "Afterimage", parent: parent, material: material)
        ShaderWarmup.add([Self.id], to: parent)
    }

    static func register(on renderer: MetalRenderer) throws {
        guard isSupported(by: renderer) else { return }

        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let source = try OpeningFog.source(
            header: header + "\n" + CombatPalette.kernel + CombatPalette.display, fragment: "Afterimage",
            shaders: SurfaceShaders())
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "scene_afterimage", library: library))
    }

    static func isSupported(by renderer: MetalRenderer) -> Bool {
        renderer.device.readWriteTextureSupport == .tier2
    }

    /// - Parameters:
    ///   - time: Of the scene, in seconds.
    ///   - blackness: What a fade takes from every pixel, from 0 to 1. It lies over both pictures and stays in the last
    ///     one.
    ///   - brightness: What the brightness screen has added to every pixel, 0 to 1.
    ///   - size: Of the picture, in pixels.
    ///   - view: In the renderer's space.
    func update(
        _ afterimage: Afterimage?, time: Double, blackness: Float, brightness: Float, size: SIMD2<Int>,
        view: CameraView
    ) {
        guard let afterimage, prepare(size, keeps: afterimage == .keeps) else {
            clear()
            return
        }

        // The next picture of the original is due.
        let isNext = time - self.time >= Self.span
        var last: Float = 0, new: Float = 1, kept: Float = 0, keeps = true
        switch afterimage {
        case _ where !hasPicture, .records, .keeps: break
        case .holds: (last, new, keeps) = (1, 0, false)
        case .blends: (last, new, keeps) = (Self.share, Self.share, isNext)
        case .dissolves(let share):
            (last, new, keeps) = (Self.share, Self.share, isNext)
            kept = hasKept ? share : 0
        case .fades: (last, new, keeps) = (Self.faintShare, Self.share, isNext)
        case .restarts: new = Self.share + Self.faintShare
        }
        if keeps {
            hasPicture = true
            // The steps keep their rhythm unless pictures are missing.
            let keepsRhythm = new < 1 && afterimage != .restarts
            self.time = keepsRhythm && time - self.time < 2 * Self.span ? self.time + Self.span : time
        }
        let isFaint = afterimage == .fades || afterimage == .restarts
        let isMixed = last > 0 && new > 0
        material.parameters.vector0 = [last, keeps ? 1 : 0, blackness, isMixed ? Self.loss : 0]
        material.parameters.vector1 = [
            new, isFaint ? -brightness : brightness, kept, afterimage == .keeps ? 1 : 0,
        ]
        cover.place(before: view)
    }

    /// Makes room for a picture. Returns whether there is any.
    ///
    /// - Parameter keeps: Whether one more picture needs room.
    private func prepare(_ size: SIMD2<Int>, keeps: Bool) -> Bool {
        if let history, history.width == size.x, history.height == size.y, hasKept || !keeps { return true }

        clear()
        guard size.x > 0, size.y > 0 else { return false }

        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = .rgba8Unorm
        descriptor.width = size.x
        descriptor.height = size.y
        descriptor.arrayLength = max(1, renderer.rasterSampleCount) * (keeps ? 2 : 1)
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        guard let texture = renderer.device.makeTexture(descriptor: descriptor) else { return false }

        texture.label = "Afterimage"
        history = texture
        hasKept = keeps
        material.textures = [.external(ExternalTextureHandle(texture: texture), colorEncoding: .linear)]
        return true
    }

    private func clear() {
        cover.hide()
        hasPicture = false
        hasKept = false
        guard history != nil else { return }

        history = nil
        material.textures = []
    }
}
