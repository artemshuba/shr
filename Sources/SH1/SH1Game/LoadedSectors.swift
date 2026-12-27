import SH1Assets
import simd

/// The sectors of the streets that the original has in memory: `WorldMap_ChunkLoad`, 0x80042EBC in the US version.
///
/// SHR has the whole map. The original finds no ground outside these sectors, so a bird cannot come from there.
struct LoadedSectors: Sendable {
    /// `s_MapChunk`
    private struct Slot {
        let place: SIMD2<Int>
        /// `materialCount`, see ``MapScene/Sector/halfPages``.
        let halfPages: Int
    }

    /// `activeChunkCount` of an area without MapFlag_OneActiveChunk and MapFlag_TwoActiveChunks.
    private static let capacity = 4
    /// `WorldMap_PaddedDistanceToChunkEdgeGet` takes Q12(1) from a distance in Q8, which makes 16 m.
    private static let margin: Float = 16
    /// `WorldGfx_CloseRangeChunksInit` looks this far ahead of Harry at `fullSpeed`, in metres and metres a second.
    private static let lookahead: Float = 5.5, fullSpeed: Float = 3.91

    /// Every sector that the area has a file for, with its ``MapScene/Sector/halfPages``.
    private let files: [SIMD2<Int>: Int]
    private var slots = [Slot?](repeating: nil, count: Self.capacity)

    /// Nil for a map of rooms, and for one that is a single piece.
    init?(_ map: MapScene) {
        guard !map.sectors.isEmpty, map.area?.isInterior == false else { return nil }

        files = Dictionary(uniqueKeysWithValues: map.sectors.map { ($0.place, $0.halfPages) })
    }

    /// Whether the original finds the ground at a point, on the axes of the renderer. Where the area has no file, it
    /// takes the ground of an empty sector.
    func hasGround(at point: SIMD2<Float>) -> Bool {
        let place = MapArea.sector(at: point)
        return files[place] == nil || slots.contains { $0?.place == place }
    }

    /// One frame. Loads what Harry comes close to, at once instead of after the way of the laser.
    ///
    /// - Parameters:
    ///   - harry: His place on the axes of the renderer.
    ///   - heading: The way he goes there, in radians.
    ///   - speed: In metres a second.
    mutating func follow(_ harry: SIMD2<Float>, heading: Float, speed: Float) {
        let ahead = simd_clamp(speed / Self.fullSpeed, 0, 1) * Self.lookahead
        let point = harry + SIMD2(sin(heading), -cos(heading)) * ahead
        let middle = MapArea.sector(at: point)

        for z in -1...1 {
            for x in -1...1 {
                let place = middle &+ SIMD2(x, z)
                guard let halfPages = files[place], Self.distance(from: point, to: place) == 0,
                    !slots.contains(where: { $0?.place == place }), let free = freeSlot(around: point)
                else { continue }

                slots[free] = Slot(place: place, halfPages: halfPages)
            }
        }
    }

    /// `WorldMap_FreeChunkGet`. The sector with the most small textures goes first, then the farthest. An empty slot
    /// counts as one without any, infinitely far away, unless such a sector stands before it.
    private func freeSlot(around point: SIMD2<Float>) -> Int? {
        var best: Int?, mostHalfPages = 0, farthest: Float = 0
        for (index, slot) in slots.enumerated() {
            if slot == nil && mostHalfPages > 0 { continue }

            let distance = slot.map { Self.distance(from: point, to: $0.place) } ?? .infinity
            let halfPages = slot?.halfPages ?? 0
            guard distance > 0 else { continue }

            if halfPages > mostHalfPages || halfPages == mostHalfPages && distance > farthest {
                best = index
                mostHalfPages = halfPages
                farthest = distance
            }
        }
        return best
    }

    /// How far a point is from a sector beyond the ``margin``.
    private static func distance(from point: SIMD2<Float>, to place: SIMD2<Int>) -> Float {
        // Sectors count along Z of the original, which is the other way round.
        let corner = SIMD2(Float(place.x), Float(-place.y - 1)) * MapArea.sectorSize
        let nearest = simd_clamp(point, corner, corner + MapArea.sectorSize)
        return max(0, simd_distance(point, nearest) - margin)
    }
}
