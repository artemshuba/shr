import Foundation
import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Rendering

/// A page of 64 by 32 texels with a hole of 8 by 8 texels at 40, 8.
private func pageWithHole() throws -> Atlas {
    var tim = Data()
    func append(_ value: Int, bytes: Int) { for byte in 0..<bytes { tim.append(UInt8(value >> (byte * 8) & 255)) } }
    for word in [16, 8, 12 + 32] { append(word, bytes: 4) }
    for half in [0, 0, 16, 1] { append(half, bytes: 2) }
    // Color 0 is transparent.
    for index in 0..<16 { append(index == 0 ? 0 : 0x3def, bytes: 2) }
    append(12 + 64 * 32 / 2, bytes: 4)
    for half in [0, 0, 64 / 4, 32] { append(half, bytes: 2) }
    for y in 0..<32 {
        for x in stride(from: 0, to: 64, by: 2) {
            append((40..<48).contains(x) && (8..<16).contains(y) ? 0 : 0x11, bytes: 1)
        }
    }
    return try Atlas(tim)
}

/// Triangles beside the hole stay solid, those that can show a texel of it do not.
@Test func holesSeparateTriangles() throws {
    let cutouts = CutoutMap(try pageWithHole())
    /// Around a square of 8 texels.
    func triangle(_ x: Float, _ y: Float) -> [MapScene.Corner] {
        [[x, y], [x + 8, y], [x, y + 8]].map { (texel: SIMD2<Float>) in
            MapScene.Corner(position: SIMD3(x, 0, y), uv: texel / [64, 32])
        }
    }

    let solid = [triangle(0, 0), triangle(30, 8), triangle(50, 8), triangle(40, 18), triangle(56, 24)]
    // The filter reads one texel beyond the edge.
    let cutout = [triangle(40, 8), triangle(44, 12), triangle(32, 8), triangle(40, 0)]
    let mixed = [solid[0], cutout[0], solid[1], cutout[1], cutout[2], solid[2], solid[3], cutout[3], solid[4]]
    let parts = cutouts.split(mixed.flatMap { $0 })
    #expect(parts.solid.map(\.position) == solid.flatMap { $0 }.map(\.position))
    #expect(parts.cutout.map(\.position) == cutout.flatMap { $0 }.map(\.position))
}

/// Most of the street has no holes, and none of its triangles is lost.
@Test(.needsDisc) func mostOfTheStreetIsSolid() throws {
    let map = try TestDisc.map(.opening, loadStory: false)
    var solid = 0, cutout = 0
    for batch in map.batches {
        let parts = CutoutMap(batch.atlas).split(batch.corners)
        #expect(parts.solid.count + parts.cutout.count == batch.corners.count)
        solid += parts.solid.count
        cutout += parts.cutout.count
    }
    #expect(cutout > 0 && cutout * 20 < solid, "\(cutout), \(solid)")
}
