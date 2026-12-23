import AtomicBase
import Foundation
import SH1Assets
import SH1Game
import simd

/// Particle_HyperBlasterBeamDraw. A one-pixel diagonal strip in
/// the PAL projection, followed by a textured 4 by 4 endpoint.
@MainActor
final class BeamMesh {
    typealias V = SIMD3<Float>
    private let part = MeshComponent(mesh: Mesh(vertices: []))
    private var active = false

    init(parent: Node, atlas: BeamAtlas, programmable: Bool) {
        let tex = TextureAsset(width: 16, height: 8, bytes: atlas.rgba)
        if programmable {
            part.material = ShaderMaterial(shaderID: CombatPalette.beamID,
                                           textures: [.generated(tex, colorEncoding: .linear)],
                                           fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        } else {
            let material = TextureMaterial(diffuse: .generated(tex), lightingEnabled: false,
                                           blendMode: .additive, cullMode: .none)
            material.usesVertexColor = true
            part.material = material
        }
        let node = Node(name: "Hyper Blaster sight")
        node.addComponent(part)
        parent.addChild(node)
    }

    func update(_ beam: BlasterBeam?, eye: V, origin: V, yaw: Float, pitch: Float, fov: Float) {
        guard active || beam != nil else { return }
        active = beam != nil
        let vertices = beam.map { Self.vertices($0, eye: eye, origin: origin, yaw: yaw, pitch: pitch, fov: fov) } ?? []
        part.mesh.mutateVertices { $0 = vertices }
    }

    static func vertices(_ beam: BlasterBeam, eye: V, origin: V, yaw: Float, pitch: Float, fov: Float) -> [Vertex] {
        let right = V(cos(yaw),0,sin(yaw))
        let up = V(sin(yaw)*sin(pitch), cos(pitch), -cos(yaw)*sin(pitch))
        let forward = simd_cross(up, right)
        let pixel = 2 * tan(fov * .pi / 360) / 255
        let rgb: V = switch beam.color {
        case .red: [1,0,0]
        case .yellow: [1,1,0]
        case .green: [0,1,0]
        }
        func vertex(_ point: V, _ u: Int, _ v: Int, _ intensity: Int) -> Vertex {
            let tint = rgb * (Float(intensity & 255) / 255)
            return Vertex(position: Vector3(point.x,point.y,point.z), color: Vector3(tint.x,tint.y,tint.z),
                          uv: Vector2((Float(u)+0.5)/16, (Float(v)+0.5)/8))
        }

        // gte_stszotz reads SZ >> 2. One further shift gives 32
        // buckets per metre. Equal buckets are drawn in reverse order.
        var packets: [(depth: Int, vertices: [Vertex])] = []
        var a = beam.point(0) - origin
        for i in 0..<beam.count {
            let b = beam.point(i+1) - origin
            defer { a = b }
            let z0 = simd_dot(a-eye, forward), z1 = simd_dot(b-eye, forward)
            let bucket = Int(z0 * 32)
            guard (1...254).contains(bucket), z1 > 0 else { continue }
            if (1...254).contains(Int(z1 * 32)) {
                let delta = (b-eye) / z1 - (a-eye) / z0
                let side: Float = simd_dot(delta, right) * simd_dot(delta, up) < 0 ? -1 : 1
                let step = (right * side - up) * pixel
                let level = 255 - 17 * i
                let row = bucket >> 5
                let p = vertex(a,10,row,level)
                let q = vertex(b,10,row,level-17)
                let r = vertex(a + step*z0,13,row,level)
                let s = vertex(b + step*z1,13,row,level-17)
                packets.append((bucket,[p,q,r,r,q,s]))
            }
            if i+1 == beam.count {
                // Bias the end cap towards the eye to keep it on the wall.
                let cap = b - forward / 256
                let size = 4 * pixel * z1
                packets.append((bucket,[vertex(cap,3,0,192), vertex(cap-up*size,3,4,192),
                                        vertex(cap+right*size,7,0,192)]))
            }
        }
        return packets.reversed().sorted { $0.depth > $1.depth }.flatMap(\.vertices)
    }
}
