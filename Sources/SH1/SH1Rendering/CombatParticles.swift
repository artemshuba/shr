import AtomicBase
import Foundation
import SH1Assets
import SH1Game
import simd

/// BLD.TIM, PAL texture page 11. Keep the two blend passes on separate
/// meshes. Empty frames incur no draw and do not rebuild either texture.
@MainActor
final class CombatParticles {
    private let light = MeshComponent(mesh: Mesh(vertices: []))
    private let blood = MeshComponent(mesh: Mesh(vertices: []))
    private var active = false

    init(parent: Node, atlas: Atlas) {
        // PS1 blood subtracts the complementary colour from the framebuffer.
        // Approximate that in the forward pass with a dark red alpha mask.
        var pixels = atlas.rgba
        for y in 0..<256 {
            for x in 0..<224 {
                let i = (y * atlas.atlasWidth + x) * 4
                guard pixels[i+3] != 0 else { continue }
                pixels[i+3] = UInt8(min(255, Int(pixels[i+1]) * 2))
                pixels[i] = pixels[i+2] / 2
                pixels[i+1] = 4
                pixels[i+2] = 6
            }
        }
        let tex = TextureAsset(width: atlas.atlasWidth, height: atlas.atlasHeight, bytes: pixels)
        for (mesh, additive) in [(light,true),(blood,false)] {
            let material = TextureMaterial(diffuse: .generated(tex), lightingEnabled: false,
                                           blendMode: additive ? .additive : .alphaBlend, cullMode: .none)
            material.usesVertexColor = true
            mesh.material = material
            let node = Node(name: additive ? "Muzzle flash and smoke" : "Impacts")
            node.addComponent(mesh)
            parent.addChild(node)
        }
    }

    typealias V = SIMD3<Float>

    private static func quad(_ vertices: inout [Vertex], top: V, bottom: V, across: V,
                             column: Int, row: Int, palette: Int, tint: V, mirror: Bool) {
        let u = Float((palette % 4) * 256 + column * 32)
        let v = Float((palette / 4) * 256 + row * 32)
        for index in [0,1,2,2,1,3] {
            let right = index & 1 != 0
            let pos = (index < 2 ? top : bottom) + (right ? across : -across)
            let x = u + (right != mirror ? 31.5 : 0.5)
            let y = v + (index < 2 ? 0.5 : 31.5)
            vertices.append(Vertex(position: Vector3(pos.x,pos.y,pos.z), color: Vector3(tint.x,tint.y,tint.z),
                                   uv: Vector2(x / 1024,y / 1024)))
        }
    }

    func update(_ effects: CombatEffects, eye: V, origin: V, yaw: Float, pitch: Float, fog: Bool) {
        let visible = effects.flash != nil || !effects.sprites.isEmpty || !effects.stains.isEmpty
        guard visible || active else { return }
        active = visible
        let right = V(cos(yaw),0,sin(yaw))
        let up = V(sin(yaw)*sin(pitch), cos(pitch), -cos(yaw)*sin(pitch))
        var bright = [Vertex](), dark = [Vertex]()
        if let f = effects.flash {
            // func_80063A50 draws six rotated strips for 0xCC Q12 seconds.
            let center = f.muzzle - origin
            let side = simd_normalize(simd_cross(f.direction,V(0,1,0)))
            let vertical = simd_cross(side,f.direction)
            let length = Float(f.shotgun ? 0x28f : 0x333) / 4096
            let width = Float(f.shotgun ? 0xcc : 0xa3) / 4096
            let cone = Float(f.shotgun ? 0x180 : 0x100) * .pi / 2048
            for i in 0..<6 {
                let angle = f.angle + Float(i) * .pi / 3
                let radial = side * sin(angle) + vertical * cos(angle)
                let across = (side * cos(angle) - vertical * sin(angle)) * width
                let end = center + length * (f.direction * cos(cone) + radial * sin(cone))
                Self.quad(&bright, top: end, bottom: center, across: across, column: 7, row: 4, palette: 3,
                          tint: [0.375,0.375,0.125], mirror: f.mirrored)
            }
        }
        // Default blood colour maps both victims to CLUT 0. The pattern
        // selects one of two columns and eight UV orientations. Rotate the
        // local axes to keep the UV samples inside the half-texel inset.
        for stain in effects.stains {
            let point = stain.point - origin + [0,0.003,0]
            let delta = abs(point.x - eye.x) + abs(point.z - eye.z)
            guard delta <= 20 else { continue }
            let fade = fog ? max(0, min(1, (12 - simd_distance(point, eye)) / 9)) : 1
            guard fade > 0 else { continue }
            let r = stain.radius * sqrt(fade * Float(stain.intensity) / 128)
            let x = V(r,0,0), z = V(0,0,r)
            let swap = stain.pattern & 2 != 0
            let axis = swap ? -x : z
            let up = stain.pattern & 4 == 0 ? axis : -axis
            let mirrored = ((stain.pattern & 7).nonzeroBitCount & 1) != 0
            Self.quad(&dark, top: point + up, bottom: point - up, across: swap ? -z : x,
                      column: stain.column, row: stain.row, palette: 0, tint: V(repeating: 1), mirror: mirrored)
        }
        for sprite in effects.sprites {
            let point = sprite.point - origin
            let radius = sprite.radius
            let fade = fog ? max(0, min(1, (12 - simd_distance(point, eye)) / 9)) : 1
            if sprite.smoke {
                Self.quad(&bright, top: point + up * radius, bottom: point - up * radius, across: right * radius,
                          column: 7, row: sprite.row, palette: 4, tint: V(repeating: sprite.opacity * fade), mirror: false)
            } else if fade > 0 {
                let towardEye = eye - point
                let offset = towardEye / max(1,simd_length(towardEye)) * 0.125
                let size = radius * sqrt(fade * sprite.opacity)
                let center = point + offset
                Self.quad(&dark, top: center + up * size, bottom: center - up * size, across: right * size,
                          column: sprite.column, row: sprite.row, palette: 0, tint: V(repeating: 1), mirror: sprite.mirror)
            }
        }
        light.mesh.mutateVertices { $0 = bright }
        blood.mesh.mutateVertices { $0 = dark }
    }
}
