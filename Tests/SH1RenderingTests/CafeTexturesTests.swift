import SH1Assets
import Foundation
import SH1TestSupport
import simd
import Testing
@testable import SH1Rendering

@Test func cafeDetailResources() throws {
    let textures = try #require(CafeTextures())
    #expect(textures[.original] == nil)
    for surface in [CafeTextures.Surface.floor, .panelling, .uprightBoards, .upholstery, .counter, .ceiling] {
        #expect(textures[surface] != nil)
    }
}

@Test(.needsDisc)
func cafeSurfaceAssignments() throws {
    let map = try TestDisc.map(.cafe)
    var seen = Set<CafeTextures.Surface>()
    var floorUVs: [SIMD3<Float>: SIMD2<Float>] = [:]
    var repeatedCorners = 0
    // The windows have parts of their own, which change in the story.
    for batch in map.batches + map.props.flatMap(\.batches) {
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

/// Gfx_PickupItemAnimate as the running original draws it: a light from the camera, one from the left and nothing else.
@Test @MainActor func onlyTwoLightsReachACloseUp() {
    #expect(CloseUpMesh.light(on: [0, 0, 1]) == 0 && CloseUpMesh.light(on: [1, 0, 0]) == 0)
    #expect(abs(CloseUpMesh.light(on: [0, 0, -1]) - 1) < 0.001 && CloseUpMesh.light(on: [-1, 0, 0]) == 1)
    #expect(abs(CloseUpMesh.light(on: simd_normalize([-1, 0, -1])) - Float(2).squareRoot()) < 0.01)
}
