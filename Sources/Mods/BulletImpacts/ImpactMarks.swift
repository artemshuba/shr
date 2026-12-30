import AtomicBase
import Foundation
import SH1Assets
import SH1Game
import SH1Rendering
import simd

/// Bullet holes. They are cut out rather than blended, like the other textures of the PS1 street, so they take its
/// fog and its optional lighting.
@MainActor
final class ImpactMarks {
    private struct Mark {
        let center, normal: SIMD3<Float>
        /// Half the sides of the square.
        let x, y: SIMD3<Float>
        let column: Float
        /// When a newer mark took its place, on ``StrayShots/clock``.
        var retired: Double?

        func scale(_ clock: Double) -> Float {
            guard let retired else { return 1 }
            return Float(max(0, 1 - (clock - retired) / ImpactMarks.retirement))
        }
    }

    /// Beyond this many, the oldest marks shrink away. About forty shotgun shells.
    static let capacity = 512
    /// Seconds in which a mark shrinks to nothing.
    nonisolated static let retirement = 1.5

    private static let tile = 16
    private static let columns = 3
    /// Metres above the surface, clear of the street's own overlays.
    private static let lift: Float = 0.004

    let material: ShaderMaterial
    /// Includes the marks that are shrinking.
    var count: Int { marks.count }
    private let part = MeshComponent(mesh: Mesh(vertices: []))
    /// Oldest first, so the shrinking ones lead.
    private var marks = [Mark]()
    private var changed = false

    init(parent: Node, scene: StreetScene) {
        let image = TextureAsset(width: Self.tile * Self.columns, height: Self.tile, bytes: Self.picture())
        let original = TextureMaterial(
            diffuse: .generated(image), lightingEnabled: false, opacityThreshold: 0.4, cullMode: .none)
        material = scene.material(original, image: image)
        part.material = material
        part.depthBias = .decal
        part.castsShadows = false
        let node = Node(name: "Bullet marks")
        node.addComponent(part)
        parent.addChild(node)
    }

    /// Leaves out marks that would hang over an edge.
    func add(_ hit: StreetRay.Hit, shot: StrayShots.Shot, street: StreetRay, origin: SIMD3<Float>) {
        // Turn each mark differently, in quarter steps that keep the texels square to the ones below.
        let reference: SIMD3<Float> = abs(hit.normal.y) > 0.9 ? [1, 0, 0] : [0, 1, 0]
        var x = simd_normalize(simd_cross(reference, hit.normal))
        for _ in 0..<(shot.serial % 4) { x = simd_cross(hit.normal, x) }
        let y = simd_cross(hit.normal, x)

        let radius = Self.radius(shot.weapon)
        guard
            let size = [radius, radius / 2].first(where: { size in
                [x + y, x - y, -x + y, -x - y].allSatisfy {
                    // From just above the surface to just below it.
                    street.first(from: hit.point + $0 * size * 0.7 + hit.normal * 0.05, along: hit.normal * -0.1) != nil
                }
            })
        else { return }

        let column: Float =
            switch hit.surface {
            case .masonry: 0
            case .metal: 1
            case .wood: 2
            }
        marks.append(
            Mark(
                center: hit.point - origin + hit.normal * Self.lift, normal: hit.normal,
                x: x * size, y: y * size, column: column))
        changed = true
    }

    func clear() {
        guard !marks.isEmpty else { return }
        marks.removeAll()
        changed = true
    }

    /// Call once per frame, after adding its marks. A street at rest costs nothing.
    func update(clock: Double) {
        for index in 0..<max(0, marks.count - Self.capacity) where marks[index].retired == nil {
            marks[index].retired = clock
        }
        let shrinking = marks.prefix { $0.retired != nil }
        if shrinking.contains(where: { $0.scale(clock) == 0 }) {
            marks.removeAll { $0.scale(clock) == 0 }
            changed = true
        }

        if changed {
            let vertices = marks.flatMap { Self.quad($0, scale: $0.scale(clock)) }
            part.mesh.mutateVertices { $0 = vertices }
            changed = false
        } else if !shrinking.isEmpty {
            // The others stay as they are.
            let vertices = shrinking.flatMap { Self.quad($0, scale: $0.scale(clock)) }
            part.mesh.mutateVertices { $0.replaceSubrange(0..<vertices.count, with: vertices) }
        }
    }

    private static func quad(_ mark: Mark, scale: Float) -> [Vertex] {
        let normal = Vector3(mark.normal.x, mark.normal.y, mark.normal.z)
        let corners: [(Float, Float)] = [(0, 0), (1, 0), (0, 1), (0, 1), (1, 0), (1, 1)]
        return corners.map { u, v in
            let p = mark.center + mark.x * (scale * (u * 2 - 1)) + mark.y * (scale * (v * 2 - 1))
            return Vertex(
                position: Vector3(p.x, p.y, p.z), color: Vector3(1, 1, 1), normal: normal,
                uv: Vector2((mark.column + u) / Float(columns), v))
        }
    }

    /// Metres, larger than life so that the marks survive the resolution of the textures around them.
    private static func radius(_ weapon: Weapon) -> Float {
        switch weapon {
        case .shotgun: 0.035
        case .rifle: 0.075
        default: 0.055
        }
    }

    /// Three 16-texel tiles: a chipped pit, a hole with bare metal around it and a split in bark.
    private static func picture() -> [UInt8] {
        let pits: [(hole: SIMD3<Float>, rim: SIMD3<Float>, stretch: Float)] = [
            ([0.05, 0.05, 0.055], [0.27, 0.26, 0.25], 1),
            ([0.02, 0.02, 0.025], [0.4, 0.41, 0.44], 1),
            ([0.05, 0.03, 0.02], [0.4, 0.3, 0.19], 1.7),
        ]
        /// Rim radii by direction, out of 8 texels.
        let outline: [Float] = [6.8, 5.2, 6.1, 4.6, 7.2, 5.4, 6.4, 4.9]
        var pixels = [UInt8]()
        for y in 0..<tile {
            for (hole, rim, stretch) in pits {
                for x in 0..<tile {
                    let p = SIMD2(Float(x) - 7.5, (Float(y) - 7.5)) * SIMD2(stretch, 1)
                    let distance = simd_length(p)
                    let direction = Int((atan2(p.y, p.x) / .pi + 1) * 4) % outline.count
                    let color = distance < outline[direction] * 0.55 ? hole : rim * (p.y > 0 ? 0.75 : 1)
                    pixels += [UInt8(color.x * 255), UInt8(color.y * 255), UInt8(color.z * 255)]
                    pixels.append(distance < outline[direction] ? 255 : 0)
                }
            }
        }
        return pixels
    }
}
