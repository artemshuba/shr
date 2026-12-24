import AtomicBase
import Foundation
import SH1Game
import SHCore
import simd

/// The flakes of ``SnowField`` as camera-facing sprites. One additive
/// mesh lets the street, car and Harry occlude snow behind them.
@MainActor
final class Snowfall {
    /// The color of a packet that keeps the color of its texture.
    private static let neutral: Float = 128
    /// Sprites closer than 1 m have no place in the ordering table.
    private static let nearest: Float = 1

    private struct Sprite {
        let middle: SIMD3<Float>
        let radius, depth: Float
        /// Where 1 keeps the color of the texture.
        let shade: SIMD3<Float>
    }

    private var sprites = [Sprite]()
    private let part = MeshComponent(mesh: Mesh(vertices: []))
    private let material: TextureMaterial

    init(parent: Node) {
        material = TextureMaterial(
            diffuse: .generated(Self.sprite()), lightingEnabled: false, usesVertexColor: true,
            blendMode: .additive, cullMode: .none)
        material.colorEncoding = .linear
        part.material = material
        part.castsShadows = false
        let node = Node(name: "Snow")
        node.addComponent(part)
        parent.addChild(node)
    }

    /// Particle_SnowDraw uses an additive, diagonally oriented sprite. Its color comes from the vertices.
    private static func coverage(_ u: Float, _ v: Float) -> Float {
        max(0, 1 - 0.5 * (u - v) * (u - v) - 3 * (u + v) * (u + v))
    }

    private static func sprite() -> TextureAsset {
        var rgba = [UInt8]()
        for y in 0..<16 {
            for x in 0..<16 {
                let u = (Float(x) - 7.5) / 7.5, v = (Float(y) - 7.5) / 7.5
                rgba += [255, 255, 255, UInt8(255 * coverage(u, v))]
            }
        }
        return TextureAsset(width: 16, height: 16, bytes: rgba)
    }

    /// - Parameters:
    ///   - view: In the scene.
    ///   - origin: The renderer's origin on the map, where the flakes are.
    ///   - color: The color of the flakes, where the street has 48.
    ///   - beam: What lights some of them more.
    func update(
        _ flakes: [SnowFlake], view: CameraView, origin: SIMD3<Float>, fov: Float, color: SIMD3<Float>,
        beam: SnowBeam? = nil
    ) {
        let halfPixel = tan(fov * .pi / 360) / 255
        sprites.removeAll(keepingCapacity: true)
        for flake in flakes {
            let point = flake.point - origin
            let depth = simd_dot(point - view.eye, view.forward)
            guard depth > Self.nearest else { continue }

            // 4, 3 or 1 screen pixels according to the ordering-table
            // depth (gte_stszotz then >> 1, i.e. GTE Z >> 3). Keep the size stable during lens cuts.
            let pixels: Float = depth < 2 ? 4 : (depth < 8 ? 3 : 1)
            let radius = depth * halfPixel * pixels
            // The flake stands on its point, so that the ground does not cover half of it.
            // The renderer decodes the color of a vertex from sRGB, so this is the factor of the original.
            let color = color + (beam?.light(at: point) ?? .zero)
            sprites.append(
                Sprite(
                    middle: point + view.up * radius, radius: radius, depth: depth,
                    shade: flake.brightness * color / Self.neutral))
        }
        var vertices = [Vertex]()
        vertices.reserveCapacity(sprites.count * 6)
        var low = SIMD3<Float>(repeating: .infinity), high = -low
        for sprite in sprites {
            let x = view.right * sprite.radius, y = view.up * sprite.radius, middle = sprite.middle
            let tint = Vector3(sprite.shade.x, sprite.shade.y, sprite.shade.z)
            let corners = [middle - x + y, middle + x + y, middle - x - y, middle + x - y]
            low = simd_min(low, middle - sprite.radius * 2)
            high = simd_max(high, middle + sprite.radius * 2)
            for corner in [0, 1, 2, 2, 1, 3] {
                let place = corners[corner]
                vertices.append(
                    Vertex(
                        position: Vector3(place.x, place.y, place.z), color: tint,
                        uv: Vector2(Float(corner % 2), Float(corner / 2))))
            }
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
            let across = simd_dot(offset, view.right) / sprite.radius, down = -simd_dot(offset, view.up) / sprite.radius
            guard abs(across) <= 1, abs(down) <= 1 else { return nil }

            let light = 31 * Self.coverage(across, down) * sprite.shade
            return WhitePixel.Layer(depth: sprite.depth, paint: .adds(SIMD3<Int>(light, rounding: .down)))
        }
    }
}
