import AtomicBase
import Foundation
import SH1Game
import SHCore
import simd

/// The flakes of ``SnowField`` as camera-facing sprites. One additive
/// mesh lets the street, car and Harry occlude snow behind them.
@MainActor
final class Snowfall {
    /// Preset 1's snow color, which is painted into the sprite.
    private static let streetStrength = Float(EnvironmentPreset.street.snow)
    /// Sprites closer than 1 m have no place in the ordering table.
    private static let nearest: Float = 1
    private static let gamma: Float = 2.2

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
                // Particle_SnowDraw uses an additive, diagonally oriented
                // sprite modulated by preset 1's 48/128 snow colour.
                let coverage = max(0, 1 - 0.5 * (u - v) * (u - v) - 3 * (u + v) * (u + v))
                rgba += [96, 96, 96, UInt8(255 * coverage)]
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
            let shade = flake.brightness * color / Self.streetStrength
            let tint = Vector3(pow(shade.x, Self.gamma), pow(shade.y, Self.gamma), pow(shade.z, Self.gamma))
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
