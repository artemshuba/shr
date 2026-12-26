import SHCore

/// The models of the things that the functions of a map put into it.
package final class MapObjects: Sendable {
    private let library: Library
    private let sectors: [SIMD2<Int>: ModelBank]
    private let shared: ModelBank?
    /// What Harry finds in every map.
    private let items: ModelBank

    init(library: Library, sectors: [SIMD2<Int>: ModelBank], shared: ModelBank?, items: ModelBank) {
        self.library = library
        self.sectors = sectors
        self.shared = shared
        self.items = items
    }

    /// The thing as it stands in the world. Empty if the map has no such model, which the original passes over.
    package func batches(of object: PlacedObject) -> [MapScene.Batch] { batches(of: object, way: .lit) }

    /// What of the thing shines by itself, such as a lamp that is on.
    package func glows(of object: PlacedObject) -> [MapScene.Batch] { batches(of: object, way: .shining) }

    private func batches(of object: PlacedObject, way: MapBuilder.Way) -> [MapScene.Batch] {
        guard let (bank, folder) = bank(with: object) else { return [] }

        var builder = MapBuilder(library: library, folder: folder, way: way)
        guard (try? builder.add(object.model, in: bank, transform: object.transform)) != nil else { return [] }

        return builder.batches
    }

    /// WorldMap_ObjectModelLocationGet: the sectors around Harry, then what all sectors share, then the common things.
    private func bank(with object: PlacedObject) -> (bank: ModelBank, folder: String)? {
        let place = MapArea.sector(at: [object.position.x, -object.position.z])
        let around = [SIMD2(0, 0)] + [-1, 0, 1].flatMap { x in [-1, 0, 1].map { SIMD2(x, $0) } }
        for offset in around {
            if let bank = sectors[place &+ offset], bank.headers[object.model] != nil { return (bank, "BG") }
        }

        if let shared, shared.headers[object.model] != nil { return (shared, "BG") }
        if items.headers[object.model] != nil { return (items, "ITEM") }
        // A thing out of sight for now, at a place where no sector is.
        return sectors.values.first { $0.headers[object.model] != nil }.map { ($0, "BG") }
    }
}
