import SHCore
import Foundation
import simd
import Testing
@testable import SH1Assets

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
        try #require(map.cameraZones.count == 99)
        let street = map.cameraZones[26]
        #expect(street.rail.low == [-8,-211] && street.rail.high == [16,18])
        #expect(street.merge && street.limitSky && street.heights == 2.5...6)
        #expect(street.watchHeight == -0.5)
        let radio = map.cameraZones[75]
        #expect(radio.cutOnEntry && radio.cutOnExit)
        guard case .fixed(let yaw, let pitch) = radio.view else {
            Issue.record("Expected a fixed camera at the radio.")
            continue
        }
        #expect(abs(yaw + 57 * .pi / 128) < 0.0001)
        #expect(abs(pitch - 22 * .pi / 128) < 0.0001)
        let expected: (chunks: Int, objects: Int, pages: Int, sprites: Int, triangles: Int, texture: String) = switch location {
        case .opening: (10, 368, 17, 768, 39432, "THRB502H")
        case .cafe: (2, 84, 7, 48, 4384, "THRCF1")
        case .town: (9, 378, 15, 495, 37260, "THR1201F")
        }
        #expect(map.chunks == expected.chunks)
        #expect(map.instances == expected.objects)
        #expect(map.batches.count == expected.pages)
        #expect(map.foliage?.sprites.count == expected.sprites)
        #expect(map.triangles == expected.triangles)
        let page = try #require(map.batches.first { $0.texture == expected.texture })
        #expect(!page.corners.isEmpty)
        #expect(map.batches.allSatisfy { batch in
            batch.corners.count.isMultiple(of: 3) && batch.overlays.count.isMultiple(of: 3) &&
            (batch.corners + batch.overlays).allSatisfy {
                (0...1).contains($0.uv.x) && (0...1).contains($0.uv.y)
            }
        })
        if location == .cafe {
            // MAT_NEAR shares the tile plane. Both POS7_HID prints flank
            // the pinball machine. They must survive batching as decals.
            let decals = map.batches.flatMap(\.overlays).map(\.position)
            let mat = decals.filter {
                $0.y == 0 && (1.02...1.65).contains($0.x) && (-269.92 ... -269.09).contains($0.z)
            }
            #expect(mat.count == 6)
            let posters = decals.filter {
                $0.z == -265 - 2/256 && (1.19...1.82).contains($0.y)
            }
            #expect(posters.filter { (2.47...2.96).contains($0.x) }.count == 6)
            #expect(posters.filter { (4.39...4.88).contains($0.x) }.count == 6)
            // Two notices on the back wall have no gap at all.
            #expect(decals.filter { $0.x == 7 && (1.69...2).contains($0.y) && (-270.64 ... -269.66).contains($0.z) }.count == 12)
        } else if location == .town {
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

@Test func openingRejectsTruncatedTracks() {
    #expect(throws: FormatError.self) { try OpeningTrack(dms: Data(), animation: Data()) }
    var data = Data(repeating: 0, count: 44)
    data[24] = 255
    #expect(throws: FormatError.self) { try OpeningTrack(dms: data, animation: Data()) }
}

@Test func rejectsMalformedCameraTables() {
    var bytes = Data(repeating: 0, count: 0x3d0 + 48)
    #expect(throws: FormatError.self) { try CameraZone.decode(bytes) }
    bytes[0x3d0+24+16] = 1
    bytes[0x3d0+21] = 0xf0
    #expect(throws: FormatError.self) { try CameraZone.decode(bytes) }
    bytes[0x3d0+21] = 0
    bytes[0x3d0] = 1
    #expect(throws: FormatError.self) { try CameraZone.decode(bytes) }
}
