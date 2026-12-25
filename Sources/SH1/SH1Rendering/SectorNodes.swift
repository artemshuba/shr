import AtomicBase
import SH1Assets
import simd

/// The sectors of a map, of which only those around Harry are in the picture.
@MainActor
final class SectorNodes {
    /// The fog of the streets hides everything long before. Metres from the camera to the nearest side of a sector.
    private static let reach: Float = 80

    private let isInterior: Bool
    private let nodes: [SIMD2<Int>: Node]

    /// - Parameter root: Takes the nodes, which hold nothing yet.
    init(_ map: MapScene, under root: Node) {
        isInterior = map.area?.isInterior == true
        nodes = Dictionary(uniqueKeysWithValues: map.sectors.map { ($0.place, Node(name: "Sector \($0.place)")) })
        for node in nodes.values { root.addChild(node) }
    }

    subscript(place: SIMD2<Int>) -> Node? { nodes[place] }

    /// - Parameters:
    ///   - harry: The game draws the room that he is in and no other one.
    ///   - hasFog: Without it the player looks as far as the streets go.
    func update(harry: SIMD2<Float>, camera: SIMD2<Float>, hasFog: Bool) {
        let room = MapArea.sector(at: harry)
        for (place, node) in nodes {
            let isVisible = isInterior ? place == room : !hasFog || Self.distance(from: camera, to: place) < Self.reach
            if node.isVisible != isVisible { node.isVisible = isVisible }
        }
    }

    private static func distance(from point: SIMD2<Float>, to place: SIMD2<Int>) -> Float {
        let half = MapArea.sectorSize / 2
        let middle = (SIMD2(Float(place.x), Float(place.y)) + 0.5) * MapArea.sectorSize * [1, -1]
        return simd_length(simd_max(abs(point - middle) - half, .zero))
    }
}
