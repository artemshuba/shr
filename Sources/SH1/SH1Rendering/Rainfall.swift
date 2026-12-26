import AtomicBase
import Metal
import SH1Assets
import SH1Game
import SHCore
import simd

/// The drops of ``RainField`` as the sprites of Particle_RainDraw, added to the picture behind them.
@MainActor
final class Rainfall {
    private static let id = "shr.map0_s00.rain"
    /// Sprites closer than 1 m have no place in the ordering table.
    private static let nearest: Float = 1
    /// The palettes darken from 2 to 7 m, one per metre. Everything else takes the first.
    private static let shadedDepths = 2..<8
    /// The share of a sprite cell between its edge and the middle of its outer pixels.
    private static let inset: Float = 0.5 / 16
    /// Fully shown sprites have this color, as every texture color of the PS1.
    private static let neutral: Float = 128
    /// A streak gets brighter from picture to picture up to a limit, and is always this much bluer.
    private static let streakGrowth = 31, fullStreak: Float = 32, streakBlue: Float = 24
    /// In metres. Keeps a splash above the ground it lies on.
    private static let splashLift: Float = 0.01
    /// Splashes last this many pictures.
    private static let splashSteps: Float = 16
    /// The drops shine in the light of the lighter, and their splashes turn a little red.
    static let litDrop = SIMD3<Float>(18, 8, 8)
    private static let litSplash = SIMD3<Float>(10, 0, 0)

    private struct Sprite {
        let corners: [SIMD3<Float>]
        let shade: SIMD3<Float>
        let isSplash: Bool
    }

    private let node = Node(name: "Rain")
    private let part: MeshComponent

    init(parent: Node, sprites: RainSprites) {
        let count = StreetWeather.particleCount * 6
        part = MeshComponent(
            mesh: Mesh(vertices: Array(repeating: Vertex(position: .zero, color: .zero, uv: .zero), count: count)))
        part.castsShadows = false
        let image = TextureAsset(width: sprites.width, height: sprites.height, bytes: sprites.rgba)
        part.material = Self.material(image)
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
        ShaderWarmup.add([Self.id], to: parent)
    }

    /// A sprite with `image` that is added to the picture behind it, times its vertex color.
    static func material(_ image: TextureAsset) -> ShaderMaterial {
        ShaderMaterial(
            shaderID: id, textures: [.generated(image, colorEncoding: .linear)],
            fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
    }

    static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let source = try OpeningFog.source(
            header: header + "\n" + CombatPalette.kernel + CombatPalette.display, fragment: "Rain",
            shaders: SurfaceShaders())
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "rain_surface", library: library))
    }

    /// - Parameters:
    ///   - view: On the map, where the drops are.
    ///   - origin: The renderer's origin on the map.
    ///   - splashShift: See ``StreetWeather/splashShift``.
    ///   - color: The color of the drops, where 128 keeps the one of the picture.
    ///   - isLit: Whether Harry has the lighter.
    func update(
        _ drops: [RainDrop], view: CameraView, origin: SIMD3<Float>, fov: Float, splashShift: Int,
        color: SIMD3<Float>, isLit: Bool
    ) {
        node.isVisible = !drops.isEmpty
        guard !drops.isEmpty else { return }

        let right = view.pictureRight
        let pixel = PALCamera.pixel(fov: fov)
        part.mesh.mutateVertices { vertices in
            for i in 0..<vertices.count / 6 {
                let drop = i < drops.count ? drops[i] : nil
                let depth = drop.map { view.depth(of: $0.point) } ?? 0
                guard let drop, depth > Self.nearest else {
                    for k in 0..<6 { vertices[i * 6 + k].position = .zero }
                    continue
                }

                let sprite = Self.sprite(
                    drop, width: right * depth * pixel, splashShift: splashShift, color: color, isLit: isLit)
                Self.write(sprite, depth: depth, origin: origin, to: &vertices, at: i * 6)
            }
        }
    }

    private static func sprite(
        _ drop: RainDrop, width: SIMD3<Float>, splashShift: Int, color: SIMD3<Float>, isLit: Bool
    ) -> Sprite {
        switch drop {
        case .falling(let from, let to):
            // By day the original takes a share of the fog away, but looks it up for a 64th of the depth, where there
            // is none.
            return Sprite(corners: [from, from + width, to, to + width], shade: color / neutral, isSplash: false)
        case .streak(let from, let to, let step):
            let level = step < streakGrowth ? Float(step) : fullStreak
            return Sprite(
                corners: [from, from + width, to, to + width], shade: [level, level, level + streakBlue] / neutral,
                isSplash: false)
        case .splash(let center, let step):
            let size = step * Float(1 << splashShift) / 4096
            let middle = center + [0, splashLift, 0]
            let corners = [SIMD2<Float>(-1, -1), [1, -1], [-1, 1], [1, 1]].map {
                middle + SIMD3($0.x, 0, $0.y) * size
            }
            let shade = SIMD3(repeating: max(0, (neutral - 8 * step) * (1 - step / splashSteps)))
            return Sprite(
                corners: corners, shade: (isLit ? shade + litSplash : shade) / neutral, isSplash: true)
        }
    }

    private static func write(
        _ sprite: Sprite, depth: Float, origin: SIMD3<Float>, to vertices: inout [Vertex], at start: Int
    ) {
        let palette = shadedDepths.contains(Int(depth)) ? Int(depth) : 0
        let shade = sprite.shade
        for (k, corner) in [0, 1, 2, 2, 1, 3].enumerated() {
            let point = sprite.corners[corner] - origin
            let u: Float = corner % 2 == 0 ? inset : 1 - inset, v: Float = corner < 2 ? inset : 1 - inset
            vertices[start + k] = Vertex(
                position: Vector3(point.x, point.y, point.z), color: Vector3(shade.x, shade.y, shade.z),
                uv: Vector2((u + (sprite.isSplash ? 1 : 0)) / 2, (Float(palette) + v) / Float(RainSprites.palettes)))
        }
    }
}

private extension RainDrop {
    /// Where the original sorts the sprite.
    var point: SIMD3<Float> {
        switch self {
        case .falling(_, let to), .streak(_, let to, _): to
        case .splash(let center, _): center
        }
    }
}
