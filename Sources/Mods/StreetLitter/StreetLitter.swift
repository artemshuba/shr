import AtomicBase
import Foundation
import SH1Rendering

/// Leaves, paper and gutter dirt on the opening street. The original street is bare.
struct StreetLitter: StreetMod {
    let title = "Leaves and Litter"

    /// The silt of ``StreetGutters``.
    func surfaceLayer() throws -> SurfaceLayer? {
        guard let file = Bundle.module.url(forResource: "StreetSilt", withExtension: "metal", subdirectory: "Shaders")
        else { throw CocoaError(.fileNoSuchFile) }

        return SurfaceLayer(function: "street_silt", source: try String(contentsOf: file, encoding: .utf8))
    }

    func addition(to street: StreetScene) throws -> StreetAddition {
        let map = street.map
        let art = LitterArt(papers: try map.disc.map(PaperPicture.all(in:)) ?? [])
        let original = TextureMaterial(
            diffuse: .generated(art.image), lightingEnabled: false, opacityThreshold: 0.4, cullMode: .none)
        let material = street.material(original, image: art.image)

        let gutters = StreetGutters(map.batches)
        let scatter = LitterScatter(map.batches, foliage: map.foliage, gutters: gutters)
        let part = MeshComponent(
            mesh: Mesh(vertices: LitterMesh.vertices(scatter.pieces, art: art, origin: street.origin)))
        part.material = material
        part.depthBias = .decal
        part.castsShadows = false
        let node = Node(name: "Street litter")
        node.addComponent(part)

        return StreetAddition(node: node, materials: [material], layer: gutters.layer(origin: street.origin))
    }
}
