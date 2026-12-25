import SH1TestSupport
import Testing
import simd
@testable import SH1Assets
@testable import SH1Rendering

/// Packets of func_800D82AC and func_800D8454 for a star of 40 units with `D_800EBC14` at 300: their number, their
/// corners in pixels and the colors of these. EUR map7_s03_3.c at ae9ba34 with the PAL table, compiled for the host.
@Test(.needsDisc) func starMatchesPackets() throws {
    let shape = StarShape(colors: try TestDisc.combatAssets().embers.starColors)
    let corners = shape.corners(size: 40, angle: 300)
    // Two triangles a packet, with its corners 0, 1, 2, 2, 1 and 3.
    #expect(corners.count == 288 * 6)

    let rows: [(packet: Int, places: [SIMD2<Float>], colors: [SIMD3<Float>])] = [
        (0, [[12, 25], [0, 0], [29, 38], [21, 19]], [.zero, [20, 20, 20], .zero, .zero]),
        (5, [[19, -22], [0, 0], [23, -42], [9, -28]], [.zero, [20, 20, 20], .zero, .zero]),
        (16, [[0, 29], [0, 0], [12, 46], [14, 25]], [.zero, [20, 20, 20], .zero, .zero]),
        (21, [[14, -25], [0, 0], [12, -47], [0, -29]], [.zero, [20, 20, 20], .zero, .zero]),
        (28, [[-10, 9], [0, 0], [0, 146], [9, 9]], [.zero, [32, 32, 16], .zero, .zero]),
        (30, [[9, -10], [0, 0], [0, -146], [-10, -10]], [.zero, [32, 32, 16], .zero, .zero]),
        (
            32, [[0, 0], [0, 7], [0, 0], [1, 7]],
            [[178, 163, 159], [144, 130, 136], [178, 163, 159], [144, 130, 136]]
        ),
        (39, [[0, 52], [0, 60], [10, 51], [11, 58]], [[13, 6, 25], .zero, [13, 6, 25], .zero]),
        (
            150, [[17, -42], [20, -49], [8, -45], [10, -52]],
            [[26, 13, 50], [13, 6, 25], [26, 13, 50], [13, 6, 25]]
        ),
        (287, [[-11, 51], [-12, 58], [0, 52], [0, 60]], [[13, 6, 25], .zero, [13, 6, 25], .zero]),
    ]
    for row in rows {
        // A packet of the disc has its second corner further out, and here further around.
        let order = row.packet < 32 ? [0, 1, 2, 5] : [0, 2, 1, 5]
        let shown = order.map { corners[row.packet * 6 + $0] }
        for (corner, (place, color)) in zip(shown, zip(row.places, row.colors)) {
            // The original cuts the length and then the place to whole pixels.
            #expect(simd_reduce_max(simd_abs(corner.place - place)) <= 2, "\(row.packet): \(corner.place)")
            #expect(simd_reduce_max(simd_abs(corner.color * 255 - color)) < 0.5, "\(row.packet): \(corner.color)")
        }
    }
}
