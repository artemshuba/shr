import AtomicBase
import SH1Assets
import simd

/// Leaves, paper and gutter dirt on the opening street. This is an enhancement. The original street is bare.
@MainActor
final class StreetLitter {
    enum LitterError: Error { case unavailable }

    /// Metres above the ground, over the blood.
    private static let leafLift: Float = 0.008
    /// The base color of a surface, its detail and its wear.
    private static let layerCount = 3
    /// The squares along each side of a crumpled page.
    private static let pageCells = 5
    /// The size of a wrinkle in metres.
    private static let wrinkleSize: Float = 0.07

    /// Takes the lighting and fog of the street.
    let material: ShaderMaterial
    private let root = Node(name: "Street litter")
    private let gutters: TextureReference
    private let gutterParameters: [SIMD4<Float>]

    init(
        batches: [MapScene.Batch], foliage: MapScene.Foliage?, papers: [PaperPicture], origin: SIMD3<Float>, fog: Bool
    ) {
        let art = LitterArt(papers: papers)
        let original = TextureMaterial(
            diffuse: .generated(art.image), lightingEnabled: false, opacityThreshold: 0.4, cullMode: .none)
        material = OpeningFog.material(original, image: art.image, enabled: fog)

        let gutters = StreetGutters(batches)
        self.gutters = .generated(gutters.image(), colorEncoding: .linear)
        gutterParameters = gutters.parameters(origin: origin)

        let scatter = LitterScatter(batches, foliage: foliage)
        var vertices = [Vertex]()
        for piece in scatter.pieces {
            switch piece.kind {
            case .leaf(let leaf):
                vertices += Self.leaf(piece, area: art.area(leaf, tint: piece.variant), origin: origin)
            case .note:
                vertices += Self.page(piece, pictures: art.notes, origin: origin)
            case .newspaper:
                vertices += Self.page(piece, pictures: art.newspapers, origin: origin)
            }
        }
        let part = MeshComponent(mesh: Mesh(vertices: vertices))
        part.material = material
        part.depthBias = .decal
        part.castsShadows = false
        root.addComponent(part)
    }

    func setFog(_ enabled: Bool) { material.parameters.vector0.w = enabled ? 1 : 0 }

    /// Shows or hides the silt on a surface of the street.
    func setSilt(_ enabled: Bool, on surface: ShaderMaterial) {
        surface.parameters.vector12 = enabled ? gutterParameters[0] : .zero
        surface.parameters.vector13 = enabled ? gutterParameters[1] : .zero
        guard enabled, let atlas = surface.textures.first else { return }

        // The map comes after the two layers of a detailed surface.
        let layers = Array(surface.textures.prefix(Self.layerCount))
        surface.textures = layers + Array(repeating: atlas, count: Self.layerCount - layers.count) + [gutters]
    }

    func show(in parent: Node) { parent.addChild(root) }

    func hide() { root.removeFromParent() }

    /// Two halves that rise from a fold in the middle. A flat square would shrink to a line in the low view of the
    /// game camera.
    private static func leaf(
        _ piece: LitterScatter.Piece, area: LitterArt.Area, origin: SIMD3<Float>
    ) -> [Vertex] {
        let center = piece.center - origin + [0, leafLift, 0]
        let x = SIMD3(cos(piece.yaw), 0, sin(piece.yaw)) * piece.radius
        let z = SIMD3(-sin(piece.yaw), 0, cos(piece.yaw)) * piece.radius

        func vertex(_ u: Float, _ v: Float) -> Vertex {
            let rise = abs(u * 2 - 1) * piece.fold * piece.radius
            let p = center + x * (u * 2 - 1) + z * (v * 2 - 1) + [0, rise, 0]
            let uv = area.origin + SIMD2(u, v) * area.size
            return Vertex(
                position: Vector3(p.x, p.y, p.z), color: Vector3(1, 1, 1), normal: Vector3(0, 1, 0),
                uv: Vector2(uv.x, uv.y))
        }
        return [Float(0), 0.5].flatMap { u in
            [(u, 0), (u, 1), (u + 0.5, 0), (u + 0.5, 0), (u, 1), (u + 0.5, 1)].map { vertex($0, $1) }
        }
    }

    /// Paper with low wrinkles.
    private static func page(
        _ piece: LitterScatter.Piece, pictures: [LitterArt.Area], origin: SIMD3<Float>
    ) -> [Vertex] {
        guard !pictures.isEmpty else { return [] }

        let area = pictures[piece.variant % pictures.count]
        let center = piece.center - origin + [0, leafLift, 0]
        let x = SIMD3(cos(piece.yaw), 0, sin(piece.yaw)), z = SIMD3(-sin(piece.yaw), 0, cos(piece.yaw))

        func point(_ u: Float, _ v: Float) -> SIMD3<Float> {
            let half = area.shape * piece.radius
            let flat = x * (u * 2 - 1) * half.x + z * (v * 2 - 1) * half.y
            let place = SIMD2(piece.center.x + flat.x, piece.center.z + flat.z) / wrinkleSize
            return center + flat + [0, piece.fold * StreetPatches.noise(place, seed: 61), 0]
        }
        func vertex(_ u: Float, _ v: Float) -> Vertex {
            let step: Float = 0.05, p = point(u, v)
            let normal = simd_normalize(simd_cross(point(u, v + step) - p, point(u + step, v) - p))
            let uv = area.origin + SIMD2(u, v) * area.size
            return Vertex(
                position: Vector3(p.x, p.y, p.z), color: Vector3(1, 1, 1),
                normal: Vector3(normal.x, normal.y, normal.z), uv: Vector2(uv.x, uv.y))
        }
        let cells = Float(pageCells)
        return (0..<pageCells * pageCells).flatMap { cell in
            let u = Float(cell % pageCells), v = Float(cell / pageCells)
            return [(0, 0), (0, 1), (1, 0), (1, 0), (0, 1), (1, 1)].map { (i: Float, j: Float) in
                vertex((u + i) / cells, (v + j) / cells)
            }
        }
    }
}
