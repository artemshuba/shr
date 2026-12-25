import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Some places let Harry through and keep the enemies out.
@Test(.needsDisc)
func barriersStopEnemiesOnly() throws {
    let street = TownCollision(map: try TestDisc.map(.town, loadStory: false))
    typealias Surfaces = TownCollision.Surfaces
    #expect(street.surfaces == Surfaces.map)

    // The place of the barrier in the old town, with the north of SHR at the negative end.
    let inside = street.surrounding(enemyAt: [195, 93]).surfaces
    #expect(inside & Surfaces.block != 0 && inside & Surfaces.map != 0 && inside & Surfaces.objects == 0)
    for point: SIMD2<Float> in [[195, -93], [190, 93], [200, 93], [195, 97], [0, 0]] {
        #expect(street.surrounding(enemyAt: point).surfaces == Surfaces.map)
    }
}
