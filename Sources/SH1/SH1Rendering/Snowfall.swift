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

    private static func sprite() -> TextureAsset {
        var rgba = [UInt8]()
        for y in 0..<16 {
            for x in 0..<16 {
                let u = (Float(x) - 7.5) / 7.5, v = (Float(y) - 7.5) / 7.5
                // Particle_SnowDraw uses an additive, diagonally oriented sprite. Its color comes from the vertices.
                let coverage = max(0, 1 - 0.5 * (u - v) * (u - v) - 3 * (u + v) * (u + v))
                rgba += [255, 255, 255, UInt8(255 * coverage)]
            }
        }
        return TextureAsset(width: 16, height: 16, bytes: rgba)
    }

    /// - Parameters:
    ///   - view: In the scene.
    ///   - origin: The renderer's origin on the map, where the flakes are.
    ///   - color: The color of the flakes, where the street has 48.
    func update(_ flakes: [SnowFlake], view: CameraView, origin: SIMD3<Float>, fov: Float, color: SIMD3<Float>) {
        let right = view.right, up = view.up, forward = view.forward
        let halfPixel = tan(fov * .pi / 360) / 255
        var vertices = [Vertex]()
        vertices.reserveCapacity(flakes.count * 6)
        for flake in flakes {
            let point = flake.point - origin
            let depth = simd_dot(point - view.eye, forward)
            guard depth > Self.nearest else { continue }

            // 4, 3 or 1 screen pixels according to the ordering-table
            // depth (gte_stszotz then >> 1, i.e. GTE Z >> 3). Keep the size stable during lens cuts.
            let pixels: Float = depth < 2 ? 4 : (depth < 8 ? 3 : 1)
            let radius = depth * halfPixel * pixels
            let x = right * radius, y = up * radius
            // The flake stands on its point, so that the ground does not cover half of it.
            let middle = point + y
            // The renderer decodes the color of a vertex from sRGB, so this is the factor of the original.
            let shade = flake.brightness * color / Self.neutral
            let tint = Vector3(shade.x, shade.y, shade.z)
            let corners = [middle - x + y, middle + x + y, middle - x - y, middle + x - y]
            for corner in [0, 1, 2, 2, 1, 3] {
                let place = corners[corner]
                vertices.append(
                    Vertex(
                        position: Vector3(place.x, place.y, place.z), color: tint,
                        uv: Vector2(Float(corner % 2), Float(corner / 2))))
            }
        }
        part.mesh.mutateVertices { $0 = vertices }
    }
}
