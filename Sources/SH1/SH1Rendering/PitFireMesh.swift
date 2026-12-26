import AtomicBase
import Metal
import SH1Assets
import SH1Game
import SHCore
import simd

/// The flames and sparks of a ``FirePit``, or of a scene with a ``ParticlePicture``, as the sprites of fire.c.
@MainActor
final class PitFireMesh {
    /// One sprite of the picture and its size on the screen.
    private struct Sprite {
        /// The corners of the texture page's first tile. The flames have 64 texels a side and the sparks 8.
        static let spark = Sprite(origin: [0, 120], texels: 8, size: 4.0 / 256, pixels: 1, turned: false)

        /// Where it begins on the texture page.
        let origin: SIMD2<Float>
        let texels: Float
        /// In metres, and in pixels at least.
        let size, pixels: Float
        /// The game draws the flames upside down and mirrored.
        let turned: Bool

        static func flame(_ index: Int) -> Sprite {
            let origins: [SIMD2<Float>] = [[0, 128], [64, 128], [64, 192]]
            return Sprite(origin: origins[index], texels: 64, size: 120.0 / 256, pixels: 2, turned: true)
        }
    }

    /// The shader. The fragments add up like texture page 0x6D, which the drool of the boss uses as well.
    static let id = "shr.map1_s05.fire"
    /// Sprites with this color show their picture as it is.
    private static let neutral: Float = 128
    private static let white: Float = 248
    private static let triangles = [0, 1, 2, 2, 1, 3]
    /// From the corner of a texel to its middle.
    private static let middle: Float = 0.5
    private static let hidden = Vertex(position: .zero, color: .zero, uv: .zero)

    private let node = Node(name: "Pit fire")
    private let part: MeshComponent
    private let material: ShaderMaterial
    private let atlasSize: SIMD2<Float>

    init(parent: Node, sprites: FireSprites) {
        let atlas = sprites.atlas
        atlasSize = [Float(atlas.atlasWidth), Float(atlas.atlasHeight)]
        part = MeshComponent(mesh: Mesh(vertices: []))
        part.castsShadows = false
        let image = TextureAsset(width: atlas.atlasWidth, height: atlas.atlasHeight, bytes: atlas.rgba)
        material = ShaderMaterial(
            shaderID: Self.id, textures: [.generated(image, colorEncoding: .linear)],
            fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        part.material = material
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
        ShaderWarmup.add([Self.id], to: parent)
    }

    static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let source = try OpeningFog.source(
            header: header + "\n" + CombatPalette.kernel + CombatPalette.display, fragment: "PitFire",
            shaders: SurfaceShaders())
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "pit_fire", library: library))
    }

    /// - Parameters:
    ///   - view: In the renderer's space.
    ///   - origin: The renderer's origin on the map.
    ///   - lift: What the brightness setting adds to every pixel, in 8-bit levels.
    func update(_ particles: [FireParticle], view: CameraView, origin: SIMD3<Float>, fov: Float, lift: Float) {
        node.isVisible = !particles.isEmpty
        guard !particles.isEmpty else { return }

        material.parameters.vector0.x = lift / Self.white
        let pixel = PALCamera.pixel(fov: fov)
        part.mesh.mutateVertices { vertices in
            vertices.removeAll(keepingCapacity: true)
            for particle in particles {
                let center = particle.position - origin
                let depth = view.depth(of: center)
                guard depth > 0 else { continue }

                append(particle, at: center, pixel: depth * pixel, view: view, to: &vertices)
            }
            // A mesh without vertices is no mesh.
            if vertices.isEmpty { vertices = Array(repeating: Self.hidden, count: 3) }
        }
    }

    /// The fire of a scene, whose corners the program of the map has set itself.
    func update(_ flames: [ParticlePicture.Flame], view: CameraView, origin: SIMD3<Float>, lift: Float) {
        node.isVisible = !flames.isEmpty
        guard node.isVisible else { return }

        material.parameters.vector0.x = lift / Self.white
        let vertices = flames.flatMap { vertices(of: $0, view: view, origin: origin) }
        part.mesh.mutateVertices { $0 = vertices }
    }

    private func vertices(of flame: ParticlePicture.Flame, view: CameraView, origin: SIMD3<Float>) -> [Vertex] {
        Self.triangles.map { index in
            let corner = flame.corners[index], tint = corner.light / Self.neutral
            let point =
                corner.place - origin + view.pictureRight * corner.offset.x + view.pictureUp * corner.offset.y
            let uv = (corner.texel + Self.middle - [0, Float(FireSprites.firstLine)]) / atlasSize
            return Vertex(
                position: Vector3(point.x, point.y, point.z), color: Vector3(tint.x, tint.y, tint.z),
                uv: Vector2(uv.x, uv.y), uv1: Vector2(flame.isSpark ? 1 : 0, 0))
        }
    }

    private func append(
        _ particle: FireParticle, at center: SIMD3<Float>, pixel: Float, view: CameraView, to vertices: inout [Vertex]
    ) {
        let isSpark = particle.shape == .spark
        let sprite =
            switch particle.shape {
            case .flame(let index): Sprite.flame(index)
            case .spark: Sprite.spark
            }
        let side = max(sprite.size, sprite.pixels * pixel)
        let tint = SIMD3<Float>(particle.tint) / Self.neutral
        for corner in Self.triangles {
            let place = SIMD2<Float>(Float(corner % 2), Float(corner / 2))
            let offset = (place - 0.5) * side
            let point = center + view.pictureRight * offset.x - view.pictureUp * offset.y
            let texel = sprite.origin + (sprite.turned ? 1 - place : place) * sprite.texels
            let uv = (texel - [0, Float(FireSprites.firstLine)]) / atlasSize
            vertices.append(
                Vertex(
                    position: Vector3(point.x, point.y, point.z), color: Vector3(tint.x, tint.y, tint.z),
                    uv: Vector2(uv.x, uv.y), uv1: Vector2(isSpark ? 1 : 0, 0)))
        }
    }
}
