import AtomicBase
import SH1TestSupport
import simd
import Testing
@testable import SH1Assets
@testable import SH1Rendering

/// The parts of a map that are in the picture.
@MainActor
@Suite(.needsDisc)
struct SectorNodesTests {
    /// Of a building, the original draws the room that Harry is in and nothing else.
    @Test func roomsAppearAlone() throws {
        let map = try TestDisc.map(#require(Location(code: "1_01")))
        let sectors = SectorNodes(map, under: Node(name: "Map"))
        for room in map.sectors {
            let middle = (SIMD2(Float(room.place.x), Float(room.place.y)) + 0.5) * MapArea.sectorSize * [1, -1]
            sectors.update(harry: middle, camera: middle, hasFog: false)
            let visible = map.sectors.filter { sectors[$0.place]?.isVisible == true }.map(\.place)
            #expect(visible == [room.place])
        }
    }

    /// The fog hides the far streets. Without it all of them are there.
    @Test func streetsEndInFog() throws {
        let map = try TestDisc.map(.town)
        let sectors = SectorNodes(map, under: Node(name: "Map"))
        func visible() -> Int { map.sectors.count { sectors[$0.place]?.isVisible == true } }

        sectors.update(harry: .zero, camera: .zero, hasFog: true)
        let near = visible()
        #expect(near > 0 && near < map.sectors.count / 2)
        sectors.update(harry: .zero, camera: .zero, hasFog: false)
        #expect(visible() == map.sectors.count)
    }
}
