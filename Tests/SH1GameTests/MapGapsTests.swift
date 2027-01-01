import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// What SHR still lacks comes from the tables and functions of the disc, so that nothing falls out of it.
@Suite(.needsDisc)
struct MapGapsTests {
    /// The crash site and the café have a story of their own in SHR.
    @Test(arguments: Location.all.filter { !$0.hasOwnStory }) func nothingIsMissing(in location: Location) throws {
        let gaps = try #require(MapGaps(try TestDisc.map(location)))
        #expect(gaps.lines.isEmpty)
    }

    /// The hurt clips of every map, `harryMapAnimInfos` by way of `field_38`.
    @Test(arguments: Location.all) func hurtRates(_ location: Location) throws {
        let overlay = try TestDisc.library().file(location.name.file)
        let clips = overlay.u32(0x38) - MapEvent.overlayBase, table = overlay.u32(0x3c) - MapEvent.overlayBase
        let firstClip = 76, rows = 40
        for row in 0..<rows {
            let entry = table + row * 8, status = overlay.u16(entry + 2)
            guard (210...213).contains(status) else { continue }

            // The link is one row before the clip.
            let clip = clips + (overlay.u8(entry) - firstClip + 1) * 16
            let rate = Float(overlay.u32(clip + 8)) / 4096
            #expect(rate == (status < 212 ? location.hurtRates.x : location.hurtRates.y))
        }
    }
}
