import AtomicBase
import Foundation
import SH1Assets
import SH1Game
import simd

/// Particle_HyperBlasterBeamDraw and Particle_BeamDraw both use
/// one-pixel diagonal strips from the same page. Only the laser adds
/// the background colour and a textured four-pixel endpoint.
@MainActor
final class BeamMesh {
    typealias V = SIMD3<Float>
    private let sight = MeshComponent(mesh: Mesh(vertices: []))
    private let starter = MeshComponent(mesh: Mesh(vertices: []))
    private var activeSight = false
    private var activeCord = false

    init(parent: Node, atlas: BeamAtlas, programmable: Bool) {
        let tex = TextureAsset(width: 16, height: 8, bytes: atlas.rgba)
        func install(_ part: MeshComponent, name: String, shader: String, additive: Bool) {
            if programmable {
                part.material = ShaderMaterial(
                    shaderID: shader, textures: [.generated(tex, colorEncoding: .linear)],
                    fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
            } else {
                let material = TextureMaterial(
                    diffuse: .generated(tex), lightingEnabled: false,
                    blendMode: additive ? .additive : .alphaBlend, cullMode: .none)
                material.usesVertexColor = true
                part.material = material
            }
            part.castsShadows = false
            let node = Node(name: name)
            node.addComponent(part)
            parent.addChild(node)
        }
        install(sight, name: "Hyper Blaster sight", shader: CombatPalette.beamID, additive: true)
        install(starter, name: "Starter cord", shader: CombatPalette.cordID, additive: false)
    }

    func update(_ beam: BlasterBeam?, cord: StarterCord?, eye: V, origin: V, yaw: Float, pitch: Float, fov: Float) {
        if activeSight || beam != nil {
            activeSight = beam != nil
            let vertices =
                beam.map { Self.vertices($0, eye: eye, origin: origin, yaw: yaw, pitch: pitch, fov: fov) } ?? []
            sight.mesh.mutateVertices { $0 = vertices }
        }
        if activeCord || cord != nil {
            activeCord = cord != nil
            let vertices =
                cord.map { Self.vertices($0, eye: eye, origin: origin, yaw: yaw, pitch: pitch, fov: fov) } ?? []
            starter.mesh.mutateVertices { $0 = vertices }
        }
    }

    private struct Projection {
        let eye, right, up, forward, rgb: V
        let pixel: Float

        init(eye: V, yaw: Float, pitch: Float, fov: Float, rgb: V) {
            self.eye = eye
            self.rgb = rgb
            right = V(cos(yaw), 0, sin(yaw))
            up = V(sin(yaw) * sin(pitch), cos(pitch), -cos(yaw) * sin(pitch))
            forward = simd_cross(up, right)
            pixel = 2 * tan(fov * .pi / 360) / 255
        }

        func depth(_ point: V) -> Float { simd_dot(point - eye, forward) }

        func vertex(_ point: V, _ u: Int, _ v: Int, _ intensity: Int) -> Vertex {
            let tint = rgb * (Float(intensity & 255) / 255)
            return Vertex(
                position: Vector3(point.x, point.y, point.z), color: Vector3(tint.x, tint.y, tint.z),
                uv: Vector2((Float(u) + 0.5) / 16, (Float(v) + 0.5) / 8))
        }

        func strip(_ a: V, _ b: V, z0: Float, z1: Float, bucket: Int, from: Int, to: Int) -> [Vertex] {
            let delta = (b - eye) / z1 - (a - eye) / z0
            let side: Float = simd_dot(delta, right) * simd_dot(delta, up) < 0 ? -1 : 1
            let step = (right * side - up) * pixel
            let row = bucket >> 5
            let p = vertex(a, 10, row, from)
            let q = vertex(b, 10, row, to)
            let r = vertex(a + step * z0, 13, row, from)
            let s = vertex(b + step * z1, 13, row, to)
            return [p, q, r, r, q, s]
        }
    }

    static func vertices(_ cord: StarterCord, eye: V, origin: V, yaw: Float, pitch: Float, fov: Float) -> [Vertex] {
        let view = Projection(eye: eye, yaw: yaw, pitch: pitch, fov: fov, rgb: [1, 1, 1])
        let a = cord.right - origin, b = cord.left - origin
        let z0 = view.depth(a), z1 = view.depth(b)
        let bucket = Int(z0 * 32)
        // The regular daylight callback tests only the right-hand bucket.
        guard (1...158).contains(bucket), z1 > 0 else { return [] }
        return view.strip(a, b, z0: z0, z1: z1, bucket: bucket, from: 255, to: 255)
    }

    static func vertices(_ beam: BlasterBeam, eye: V, origin: V, yaw: Float, pitch: Float, fov: Float) -> [Vertex] {
        let rgb: V =
            switch beam.color {
            case .red: [1, 0, 0]
            case .yellow: [1, 1, 0]
            case .green: [0, 1, 0]
            }
        let view = Projection(eye: eye, yaw: yaw, pitch: pitch, fov: fov, rgb: rgb)
        // gte_stszotz reads SZ >> 2. One further shift gives 32
        // buckets per metre. Equal buckets are drawn in reverse order.
        var packets: [(depth: Int, vertices: [Vertex])] = []
        var a = beam.point(0) - origin
        for i in 0..<beam.count {
            let b = beam.point(i + 1) - origin
            defer { a = b }
            let z0 = view.depth(a), z1 = view.depth(b)
            let bucket = Int(z0 * 32)
            guard (1...254).contains(bucket), z1 > 0 else { continue }
            if (1...254).contains(Int(z1 * 32)) {
                let level = 255 - 17 * i
                packets.append((bucket, view.strip(a, b, z0: z0, z1: z1, bucket: bucket, from: level, to: level - 17)))
            }
            if i + 1 == beam.count {
                // Bias the end cap towards the eye to keep it on the wall.
                let cap = b - view.forward / 256
                let size = 4 * view.pixel * z1
                packets.append(
                    (
                        bucket,
                        [
                            view.vertex(cap, 3, 0, 192), view.vertex(cap - view.up * size, 3, 4, 192),
                            view.vertex(cap + view.right * size, 7, 0, 192),
                        ]
                    ))
            }
        }
        return packets.reversed().sorted { $0.depth > $1.depth }.flatMap(\.vertices)
    }
}
