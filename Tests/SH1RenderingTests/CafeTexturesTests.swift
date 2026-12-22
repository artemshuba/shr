import SH1Assets
import Foundation
import Testing
@testable import SH1Rendering

@Test func cafeDetailResources() throws {
    let textures = try #require(CafeTextures())
    #expect(textures[.original] == nil)
    for surface in [CafeTextures.Surface.floor, .panelling, .uprightBoards, .upholstery, .counter, .ceiling] {
        #expect(textures[surface] != nil)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func cafeSurfaceAssignments() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let map = try disc.map(.cafe)
    var seen = Set<CafeTextures.Surface>()
    var floorUVs: [SIMD3<Float>: SIMD2<Float>] = [:]
    var repeatedCorners = 0
    for batch in map.batches {
        for corners in [batch.corners, batch.overlays] where !corners.isEmpty {
            let groups = CafeTextures.groups(corners, batch: batch)
            #expect(groups.reduce(0) { $0 + $1.1.count } == corners.count)
            for (surface, group) in groups {
                seen.insert(surface)
                #expect(group.count.isMultiple(of: 3))
                #expect(group.allSatisfy { CafeTextures.Surface.identify(batch, uv: $0.uv) == surface })
                if surface == .floor {
                    for corner in group {
                        let uv = surface.coordinates(corner, atlas: batch.atlas)
                        let coord = SIMD2<Float>(uv.x, uv.y)
                        if let previous = floorUVs[corner.position] {
                            #expect(previous == coord)
                            repeatedCorners += 1
                        }
                        floorUVs[corner.position] = coord
                    }
                }
            }
        }
    }
    #expect(repeatedCorners > 0)
    #expect(seen == [.original, .floor, .panelling, .uprightBoards, .upholstery, .counter, .ceiling])
}
