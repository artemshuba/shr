import Foundation
import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The list of what is still missing comes from the disc, so that nothing falls out of it.
@Suite(.needsDisc)
struct MapGapsTests {
    /// Set it to write the list anew after a port or a fix.
    private static let updates = ProcessInfo.processInfo.environment["SHR_UPDATE_GAPS"] == "1"
    private static let file = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../docs/SH1_UNPORTED.md").standardizedFileURL
    private static let introduction = """
        # What the maps still lack

        This list is generated. `MapGaps` reads the tables and functions of every map and names what SHR has no answer
        for. Do not edit it by hand. After a change run

            SHR_UPDATE_GAPS=1 SH_DISC=<disc image> swift test --filter MapGapsTests

        The test fails when the list and the code disagree. MAP0_S00 and MAP0_S01 have a story of their own in SHR. See
        [the audit](SH1_PORT_AUDIT.md) for them. Row numbers are those of the event table of a map, and functions are
        named by their slots in its header.
        """

    @Test func listIsCurrent() throws {
        var sections = [Self.introduction]
        for location in Location.all where !location.hasOwnStory {
            let lines = try #require(MapGaps(try TestDisc.map(location))).lines
            let body = lines.isEmpty ? "Nothing." : lines.map { "- \($0)" }.joined(separator: "\n")
            sections.append("## \(location.name.id)\n\n\(body)")
        }

        let list = sections.joined(separator: "\n\n") + "\n"
        if Self.updates { try list.write(to: Self.file, atomically: true, encoding: .utf8) }
        let isCurrent = try String(contentsOf: Self.file, encoding: .utf8) == list
        #expect(isCurrent, "Run the test with SHR_UPDATE_GAPS=1.")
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
