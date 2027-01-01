import Foundation
import SH1TestSupport
import Testing
import simd

@testable import SH1Assets

@Test(.needsDisc)
func bloodLiesOnTheGround() throws {
    // The rock with the papers in Levin Street. Its ground is one layer below the blood in the same place.
    let map = try TestDisc.map(.town)
    let rock = SIMD2<Float>(-154.6, -2), reach: Float = 3
    func isNear(_ corner: MapScene.Corner) -> Bool {
        simd_distance(SIMD2(corner.position.x, corner.position.z), rock) < reach
    }
    let blood = try #require(
        map.batches.first { $0.texture == "THR0702H" && $0.layers[0]?.contains(where: isNear) == true })
    let ground = try #require(
        map.batches.first { $0.texture == "THR0001F" && $0.layers[1]?.contains(where: isNear) == true })
    #expect(blood.layers[0]?.isEmpty == false)

    // Every face is in one layer.
    #expect(ground.layers.values.reduce(0) { $0 + $1.count } == ground.corners.count)
    #expect(Set(map.batches.flatMap(\.layers.keys)).isSubset(of: -1...4))
}

@Test(.needsDisc)
func holesTakeTheColorBesideThem() throws {
    let atlas = try #require(try TestDisc.map(.town).batches.first { $0.texture == "THR0702H" }).atlas
    let source = atlas.unpacked(), pixels = atlas.smoothPixels, texels = source.count / 4
    #expect(pixels.count == source.count)

    // Only the color of holes changes, never the picture or its outline.
    let isSame = (0..<texels).allSatisfy { texel in
        let range = texel * 4..<texel * 4 + 4
        return source[range.lowerBound + 3] == 0
            ? pixels[range.lowerBound + 3] == 0 : pixels[range] == source[range]
    }
    #expect(isSame)
    #expect(pixels != source)
}
