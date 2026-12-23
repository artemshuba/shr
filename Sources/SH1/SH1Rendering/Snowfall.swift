import AtomicBase
import Foundation
import simd

/// Camera-facing flakes in a repeating world-space volume. One additive
/// mesh lets the street, car and Harry occlude snow behind them.
@MainActor
final class Snowfall {
    private struct Flake {
        let start: SIMD3<Float>
        let speed, phase: Float
    }
    /// Preset 1's snow color, which is painted into the sprite.
    private static let streetStrength = Float(EnvironmentPreset.street.snow)

    private let flakes: [Flake]
    private var falling = 0
    private let part: MeshComponent
    private let material: TextureMaterial

    init(parent: Node) {
        var seed: UInt32 = 1514
        func unit() -> Float {
            seed = seed &* 1664525 &+ 1013904223
            return Float(seed >> 8) / 16777216
        }
        flakes = (0..<1200).map { _ in
            Flake(
                start: [20 * unit(), 8 * unit(), 20 * unit()], speed: 0.62 + 0.58 * unit(),
                phase: unit() * 2 * .pi)
        }
        falling = flakes.count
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
        let uv: [SIMD2<Float>] = [[0, 0], [1, 0], [0, 1], [0, 1], [1, 0], [1, 1]]
        part = MeshComponent(
            mesh: Mesh(
                vertices: (0..<flakes.count * 6).map { i in
                    Vertex(position: .zero, color: Vector3(1, 1, 1), uv: Vector2(uv[i % 6].x, uv[i % 6].y))
                }))
        part.castsShadows = false
        let texture = TextureAsset(width: 16, height: 16, bytes: rgba)
        material = TextureMaterial(
            diffuse: .generated(texture), lightingEnabled: false,
            blendMode: .additive, cullMode: .none)
        material.colorEncoding = .linear
        part.material = material
        let node = Node(name: "Snow")
        node.addComponent(part)
        parent.addChild(node)
    }

    /// - Parameters:
    ///   - share: How many of the flakes still fall, from 0 to 1.
    ///   - strength: Their color, where the street has 48.
    func setWeather(share: Float, strength: Float) {
        falling = Int((Float(flakes.count) * share).rounded(.up))
        let color = pow(strength / Self.streetStrength, 2.2)
        guard material.color.x != color else { return }

        material.color = Vector3(color, color, color)
    }

    func update(eye: SIMD3<Float>, yaw: Float, pitch: Float, fov: Float, time: Float) {
        let right = SIMD3<Float>(cos(yaw), 0, sin(yaw))
        let up = SIMD3<Float>(sin(yaw) * sin(pitch), cos(pitch), -cos(yaw) * sin(pitch))
        let forward = simd_cross(up, right)
        let halfPixel = tan(fov * .pi / 360) / 255
        let extent = SIMD3<Float>(20, 8, 20)
        let center = SIMD3(eye.x, max(4, eye.y), eye.z)
        part.mesh.mutateVertices { vertices in
            for (i, flake) in flakes.enumerated() {
                let phase = flake.phase + time * flake.speed
                let pos = flake.start + SIMD3(0.25 * time + 0.18 * sin(phase), -time * flake.speed, 0.2 * cos(phase))
                let local = pos - center
                let p = pos - floor(local / extent + 0.5) * extent
                let distance = simd_distance(p, eye)
                let fade = min(1, max(0, distance - 0.4), max(0, (10 - distance) * 0.5), max(0, p.y * 3))
                // 4, 3 or 1 screen pixels according to the ordering-table
                // depth (gte_stszotz then >> 1, i.e. GTE Z >> 3). Keep the size stable during lens cuts.
                let depth = max(0, simd_dot(p - eye, forward))
                let pixels: Float = depth < 2 ? 4 : (depth < 8 ? 3 : 1)
                let radius = depth > 1 && i < falling ? depth * halfPixel * pixels * fade : 0
                let x = right * radius, y = up * radius
                let a = p - x + y, b = p + x + y, c = p - x - y, d = p + x - y
                let k = i * 6
                vertices[k].position = Vector3(a.x, a.y, a.z)
                vertices[k + 1].position = Vector3(b.x, b.y, b.z)
                vertices[k + 2].position = Vector3(c.x, c.y, c.z)
                vertices[k + 3].position = vertices[k + 2].position
                vertices[k + 4].position = vertices[k + 1].position
                vertices[k + 5].position = Vector3(d.x, d.y, d.z)
            }
        }
    }
}
