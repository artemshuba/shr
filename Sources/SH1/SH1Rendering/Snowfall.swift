import AtomicBase
import Foundation
import SH1Game
import SHCore
import simd

/// The flakes of ``SnowField`` as camera-facing sprites. One additive
/// mesh lets the street, car and Harry occlude snow behind them.
///
/// They have the pixels of the original's ``FlakeSprite``, or are round dots with the same light.
@MainActor
final class Snowfall {
    /// The color of a packet that keeps the color of its texture.
    private static let neutral: Float = 128
    /// Sprites closer than 1 m have no place in the ordering table.
    private static let nearest: Float = 1

    /// Texels along the picture of the round flake. It is odd, so that one texel lies exactly in the middle.
    private static let pictureSide = 17
    /// The picture is on average half as bright as its middle.
    private static let meanCoverage: Float = 0.5

    private struct Sprite {
        let middle: SIMD3<Float>
        /// Half of the side.
        let radius: Float
        let depth: Float
        let flake: FlakeSprite
        /// Where 1 keeps the color of the texture.
        let shade: SIMD3<Float>
    }

    private var sprites = [Sprite]()
    private var isRound = false
    private let part = MeshComponent(mesh: Mesh(vertices: []))
    private let dots: TextureMaterial
    /// Adds the pixels to the colors of the display, as the PS1 does. The engine's own sum of light would hide them in
    /// front of bright fog.
    private let pixels: ShaderMaterial?

    /// - Parameter programmable: Whether the renderer has ``CombatPalette``.
    init(parent: Node, programmable: Bool) {
        dots = TextureMaterial(
            diffuse: .generated(Self.sprite()), lightingEnabled: false, usesVertexColor: true,
            blendMode: .additive, cullMode: .none)
        dots.colorEncoding = .linear
        pixels = programmable ? Self.packets() : nil
        part.material = dots
        part.castsShadows = false
        let node = Node(name: "Snow")
        node.addComponent(part)
        parent.addChild(node)
        if programmable { ShaderWarmup.add([CombatPalette.beamID], to: parent) }
    }

    /// The vertices hold the whole color.
    private static func packets() -> ShaderMaterial {
        let white = TextureAsset(width: 1, height: 1, bytes: [255, 255, 255, 255])
        return ShaderMaterial(
            shaderID: CombatPalette.beamID, parameters: ShaderMaterialParameters([SIMD4(1, 0, 0, 0)]),
            textures: [.generated(white, colorEncoding: .linear)], fallbackLightingEnabled: false,
            rasterBlendMode: .alphaBlend, cullMode: .none)
    }

    /// Of the round flake, from -1 to 1 along both sides.
    private static func coverage(_ u: Float, _ v: Float) -> Float { max(0, 1 - u * u - v * v) }

    private static func sprite() -> TextureAsset {
        let middle = Float(pictureSide - 1) / 2
        var rgba = [UInt8]()
        for y in 0..<pictureSide {
            for x in 0..<pictureSide {
                let share = coverage((Float(x) - middle) / middle, (Float(y) - middle) / middle)
                rgba += [255, 255, 255, UInt8(255 * share)]
            }
        }
        return TextureAsset(width: pictureSide, height: pictureSide, bytes: rgba)
    }

    /// - Parameters:
    ///   - view: In the scene.
    ///   - origin: The renderer's origin on the map, where the flakes are.
    ///   - color: The color of the flakes, where the street has 48.
    ///   - beam: What lights some of them more.
    ///   - cover: The flakes behind this distance lie over everything that is farther away. Nil if all of them have
    ///     their own place in the picture.
    ///   - setback: How much farther away than they are the picture sorts them.
    ///   - isRound: Whether they are round dots instead of the original's pixels.
    func update(
        _ flakes: [SnowFlake], view: CameraView, origin: SIMD3<Float>, fov: Float, color: SIMD3<Float>,
        beam: SnowBeam? = nil, cover: Float? = nil, setback: Float = 0, isRound: Bool
    ) {
        let halfPixel = PALCamera.pixel(fov: fov) / 2
        self.isRound = isRound
        if let pixels { part.material = isRound ? dots : pixels }
        sprites.removeAll(keepingCapacity: true)
        for flake in flakes {
            let point = flake.point - origin
            let depth = view.depth(of: point)
            guard depth > Self.nearest else { continue }

            // The size follows the ordering-table depth (gte_stszotz then >> 1, i.e. GTE Z >> 3). Keep it stable
            // during lens cuts.
            let sprite = FlakeSprite(depth: depth)
            let radius =
                depth * halfPixel * (isRound ? 2 * sqrt(sprite.area / Self.meanCoverage / .pi) : Float(sprite.side))
            // The flake stands on its point, so that the ground does not cover half of it.
            // The renderer decodes the color of a vertex from sRGB, so this is the factor of the original.
            let color = color + (beam?.light(at: point) ?? .zero)
            // Closer to the eye or farther away, but in the same pixels.
            let share = cover.map { min($0 / depth, 1) } ?? (depth + setback) / depth
            let middle = view.eye + (point + view.pictureUp * radius - view.eye) * share
            sprites.append(
                Sprite(
                    middle: middle, radius: radius * share, depth: depth * share, flake: sprite,
                    shade: flake.brightness * color / Self.neutral))
        }
        var vertices = [Vertex]()
        vertices.reserveCapacity(sprites.count * 6)
        var low = SIMD3<Float>(repeating: .infinity), high = -low
        for sprite in sprites {
            low = simd_min(low, sprite.middle - sprite.radius * 2)
            high = simd_max(high, sprite.middle + sprite.radius * 2)
            append(sprite, view: view, to: &vertices)
        }
        let bounds =
            sprites.isEmpty
            ? nil
            : AxisAlignedBoundingBox(min: Vector3(low.x, low.y, low.z), max: Vector3(high.x, high.y, high.z))
        part.mesh.mutateVertices(conservativeBounds: bounds) { $0 = vertices }
    }

    /// What the flakes of the last update add on a ray.
    func layers(on ray: LampOcclusion.Ray, view: CameraView) -> [WhitePixel.Layer] {
        guard ray.depth > 0 else { return [] }

        return sprites.compactMap { sprite in
            guard sprite.depth < ray.depth else { return nil }

            let offset = ray.eye + ray.way * (sprite.depth / ray.depth) - sprite.middle
            let seen = view.turn(offset) / sprite.radius, across = seen.x, down = -seen.y
            guard abs(across) < 1, abs(down) < 1, let level = level(of: sprite, across, down) else { return nil }

            let light = level * sprite.shade
            return WhitePixel.Layer(depth: sprite.depth, paint: .adds(SIMD3<Int>(light, rounding: .down)))
        }
    }

    private func append(_ sprite: Sprite, view: CameraView, to vertices: inout [Vertex]) {
        func quad(_ middle: SIMD3<Float>, radius: Float, level: Float, spread: Float) {
            // A packet has 128 for the whole color, and a vertex 255.
            let unit = isRound || pixels == nil ? 1 : Self.neutral / 255
            let shade = sprite.shade * (level / FlakeSprite.white) * unit, tint = Vector3(shade.x, shade.y, shade.z)
            for corner in [0, 1, 2, 2, 1, 3] {
                let u = Float(corner % 2 * 2 - 1), v = Float(corner / 2 * 2 - 1)
                let place = middle + (view.pictureRight * u - view.pictureUp * v) * radius
                vertices.append(
                    Vertex(
                        position: Vector3(place.x, place.y, place.z), color: tint,
                        uv: Vector2(0.5 + u * spread, 0.5 + v * spread)))
            }
        }

        guard !isRound else {
            quad(sprite.middle, radius: sprite.radius, level: sprite.flake.brightest, spread: 0.5)
            return
        }

        // Each pixel shows only the solid middle of the picture.
        let half = sprite.radius / Float(sprite.flake.side)
        for texel in sprite.flake.texels {
            let across = Float(2 * texel.column + 1 - sprite.flake.side) * half
            let down = Float(2 * texel.row + 1 - sprite.flake.side) * half
            quad(
                sprite.middle + view.right * across - view.up * down, radius: half, level: texel.level, spread: 0)
        }
    }

    /// The 5-bit color of a flake at a place from -1 to 1 along both sides.
    private func level(of sprite: Sprite, _ across: Float, _ down: Float) -> Float? {
        guard !isRound else { return sprite.flake.brightest * Self.coverage(across, down) }

        let side = Float(sprite.flake.side)
        let column = Int((across + 1) / 2 * side), row = Int((down + 1) / 2 * side)
        return sprite.flake.texels.first { $0.column == column && $0.row == row }?.level
    }
}
