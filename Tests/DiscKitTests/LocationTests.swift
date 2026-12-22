import Foundation
import simd
import Testing
@testable import DiscKit

@Test func rejectsBrokenChunks() {
    #expect(throws: FormatError.self) { try MapChunk(Data([20,0,0,6])) }
    var data = Data(repeating: 0, count: 128)
    data[0] = 20
    data[4] = 84
    data[84] = 48
    data[85] = 6
    data[9] = 1
    data[24] = 124
    #expect(throws: FormatError.self) { try MapChunk(data) }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func originalMaps() throws {
    let url = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SH_DISC"]))
    let library = try Library(url: url)
    for location in Location.allCases {
        let map = try library.map(location)
        let cafe = location == .cafe
        #expect(map.chunks == (cafe ? 2 : 9))
        #expect(map.instances == (cafe ? 84 : 378))
        #expect(map.batches.count == (cafe ? 7 : 15))
        #expect(map.foliage?.sprites.count == (cafe ? 48 : 495))
        #expect(map.triangles == (cafe ? 4384 : 37260))
        let page = try #require(map.batches.first { $0.texture == (cafe ? "THRCF1" : "THR1201F") })
        #expect(!page.corners.isEmpty)
        #expect(map.batches.allSatisfy { batch in
            batch.corners.count.isMultiple(of: 3) && batch.overlays.count.isMultiple(of: 3) &&
            (batch.corners + batch.overlays).allSatisfy {
                (0...1).contains($0.uv.x) && (0...1).contains($0.uv.y)
            }
        })
        if !cafe {
            try checkBachmanSign(map)
            let glass = try #require(map.batches.first { $0.texture == "THR1202H" })
            let paneX: Float = 5683 / 256
            #expect(glass.overlays.contains { $0.position.x == paneX && (-55.35 ... -54.07).contains($0.position.z) })
            #expect(page.corners.contains { $0.position.x == paneX })

            // THR2202 and THR2203 overlap by 24 disc units at the fence.
            // Both pavement rows must reach the seam without crossing it.
            let pavement = try #require(map.batches.first { $0.texture == "THR0001F" })
            var before = false, after = false
            for i in stride(from: 0, to: pavement.corners.count, by: 3) {
                let p = pavement.corners[i..<i+3].map(\.position)
                guard p.allSatisfy({ $0.y == 38 / 256 && (-11 ... -8).contains($0.x) }) else { continue }
                let z = p.map(\.z)
                let lo = z.min()!, hi = z.max()!
                #expect(!(lo < -24 && hi > -24))
                if hi == -24 && lo < -24 { before = true }
                if lo == -24 && hi > -24 { after = true }
            }
            #expect(before && after)
        }
    }
}

@Test func signedOriginsAndFixedPointTransforms() throws {
    var bytes = Data(repeating: 0, count: 180)
    func write(_ p: Int, _ value: Int, width: Int = 4) {
        for i in 0..<width { bytes[p+i] = UInt8(truncatingIfNeeded: value >> (8*i)) }
    }
    bytes[0] = 20
    bytes[2] = 255
    bytes[3] = 6
    write(4, 160)
    bytes[8] = 1
    bytes[9] = 1
    write(20, 84)
    write(24, 100)
    bytes[84] = 1
    bytes[88] = 65
    bytes[100] = 1
    write(112, 124)
    // Quarter turn around Y, translation (-1, 0, 3) m.
    write(132, 4096, width: 2)
    write(136, 4096, width: 2)
    write(140, -4096, width: 2)
    write(148, -256)
    write(156, 768)
    write(160, 0x630)
    let chunk = try MapChunk(bytes)
    let instance = try #require(chunk.instances.first)
    #expect(instance.external)
    #expect(instance.name == "A")
    #expect(instance.transform.point([1, 2, 3]) == SIMD3<Float>(-38, 2, 242))
    bytes[124] = 1
    #expect(throws: FormatError.self) { try MapChunk(bytes) }
}

// THR0002 has two coincident quads for the wide part of the Bachman Rd sign.
// Only the west-facing triangles should sample the lettering.
private func checkBachmanSign(_ map: MapScene) throws {
    let batch = try #require(map.batches.first { $0.texture == "THR8101F" })
    let lettering = try batch.atlas.uv(96, 48, 10)
    let backing = try batch.atlas.uv(160, 161, 11)
    var west = [MapScene.Corner](), east = [MapScene.Corner]()
    for i in stride(from: 0, to: batch.corners.count, by: 3) {
        let triangle = batch.corners[i..<i+3]
        guard triangle.allSatisfy({ corner in
            let p = corner.position
            return p.x == 4213/256 && (2.3...2.63).contains(p.y) && (-105.28 ... -104.31).contains(p.z)
        }) else { continue }
        let p = triangle.map(\.position)
        let normal = simd_cross(p[1]-p[0], p[2]-p[0])
        if normal.x < 0 { west += triangle }
        if normal.x > 0 { east += triangle }
    }
    #expect(west.count == 6 && east.count == 6)
    #expect(west.contains { $0.uv == lettering })
    #expect(east.contains { $0.uv == backing })
}

@Test func rejectsTruncatedStreetCollision() {
    #expect(throws: FormatError.self) { try StreetBarrier.decode(Data(count: 0x54)) }
    var bytes = Data(count: 0x80)
    bytes[0x54+10] = 1
    #expect(throws: FormatError.self) { try StreetBarrier.decode(bytes) }
}
