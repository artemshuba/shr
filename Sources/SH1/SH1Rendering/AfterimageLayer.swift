import AtomicBase
import Metal
import SH1Assets
import SHCore
import simd

/// Lays the last picture over half of the new one, see `scene_afterimage` in Afterimage.metal.
@MainActor
final class AfterimageLayer {
    private static let id = "shr.afterimage"
    /// Just beyond the near plane.
    private static let distance: Float = 0.052
    /// Half the size of the layer. It covers any window from this close.
    private static let reach: Float = 1
    /// The corners of the layer in its two triangles.
    private static let corners: [SIMD2<Float>] = [[-1, 1], [1, 1], [-1, -1], [-1, -1], [1, 1], [1, -1]]
    /// How long the original shows a picture, in seconds.
    private static let span = 1.0 / 25
    /// The ordering table mixes the two pictures half and half.
    private static let share: Float = 0.5

    private let node = Node(name: "Afterimage")
    private let part: MeshComponent
    private let material: ShaderMaterial
    private let renderer: MetalRenderer
    /// What the last picture was. Exists only while the scene needs it.
    private var history: (any MTLTexture)?
    /// When the picture in the history was on the screen.
    private var time = 0.0
    private var hasPicture = false

    /// Nil where a shader cannot read and write the same texture.
    init?(parent: Node, renderer: MetalRenderer) {
        guard Self.isSupported(by: renderer) else { return nil }

        self.renderer = renderer
        let empty = Vertex(position: .zero, color: .zero, uv: .zero)
        part = MeshComponent(mesh: Mesh(vertices: Array(repeating: empty, count: Self.corners.count)))
        part.castsShadows = false
        part.renderLayer = .foreground
        material = ShaderMaterial(
            shaderID: Self.id, fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        part.material = material
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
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

    private static func isSupported(by renderer: MetalRenderer) -> Bool {
        renderer.device.readWriteTextureSupport == .tier2
    }

    /// - Parameters:
    ///   - time: Of the scene, in seconds.
    ///   - blackness: How much of the picture a fade hides. It lies over both pictures and stays in the last one.
    ///   - size: Of the picture, in pixels.
    ///   - view: In the renderer's space.
    func update(_ afterimage: Afterimage?, time: Double, blackness: Float, size: SIMD2<Int>, view: CameraView) {
        guard let afterimage, prepare(size) else {
            clear()
            return
        }

        var share: Float = 0, keeps = true
        switch afterimage {
        case _ where !hasPicture, .records: break
        case .holds: (share, keeps) = (1, false)
        case .blends: (share, keeps) = (Self.share, time - self.time >= Self.span)
        }
        if keeps {
            hasPicture = true
            // The steps keep their rhythm unless pictures are missing.
            self.time = afterimage == .blends && time - self.time < 2 * Self.span ? self.time + Self.span : time
        }
        material.parameters.vector0 = [share, keeps ? 1 : 0, 1 - blackness, 0]
        place(before: view)
    }

    private func place(before view: CameraView) {
        node.isVisible = true
        let center = view.point(at: [0, 0, Self.distance])
        part.mesh.mutateVertices { vertices in
            for (index, corner) in Self.corners.enumerated() {
                let point = center + (view.pictureRight * corner.x + view.pictureUp * corner.y) * Self.reach
                vertices[index].position = Vector3(point.x, point.y, point.z)
            }
        }
    }

    /// Makes room for a picture. Returns whether there is any.
    private func prepare(_ size: SIMD2<Int>) -> Bool {
        if let history, history.width == size.x, history.height == size.y { return true }

        clear()
        guard size.x > 0, size.y > 0 else { return false }

        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = .rgba8Unorm
        descriptor.width = size.x
        descriptor.height = size.y
        descriptor.arrayLength = max(1, renderer.rasterSampleCount)
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        guard let texture = renderer.device.makeTexture(descriptor: descriptor) else { return false }

        texture.label = "Afterimage"
        history = texture
        material.textures = [.external(ExternalTextureHandle(texture: texture), colorEncoding: .linear)]
        return true
    }

    private func clear() {
        node.isVisible = false
        hasPicture = false
        guard history != nil else { return }

        history = nil
        material.textures = []
    }
}
