import SH1TestSupport
import SHCore
import Foundation
import simd
import Testing
@testable import SH1Assets

@Test func rejectsBrokenChunks() {
    #expect(throws: FormatError.self) { try MapChunk(Data([20, 0, 0, 6])) }
    let truncated = MapChunkFixture(bufferOffset: 176).encode()
    #expect(throws: FormatError.self) { try MapChunk(truncated) }
}

@Test func invalidOpeningMessagePointers() {
    var overlay = AssetBytes(count: 160)
    #expect(throws: FormatError.self) { try StoryMessage.timed(16...24, in: MapMessages(overlay.data)) }
    // The table is in bounds but its first subtitle points outside the map.
    overlay.write(UInt32(0x800cb3b0), at: 0x34)
    overlay.write(UInt32.max, at: 0x80)
    #expect(throws: FormatError.self) { try StoryMessage.timed(16...24, in: MapMessages(overlay.data)) }
}

@Test(.needsDisc)
func originalMaps() throws {
    typealias Counts = (chunks: Int, objects: Int, pages: Int, sprites: Int, triangles: Int, texture: String)
    let places: [(Location, Counts)] = [
        (.opening, (16, 592, 25, 852, 57302, "THRB502H")),
        (.cafe, (2, 78, 7, 48, 3834, "THRCF1")),
        (.town, (128, 5181, 170, 13111, 510462, "THR1201F")),
    ]
    #expect(places.map(\.0) == Location.places)
    for (location, expected) in places {
        let map = try TestDisc.map(location)
        try #require(map.cameraZones.count == 99)
        let street = map.cameraZones[26]
        #expect(street.rail.low == [-8, -211] && street.rail.high == [16, 18])
        #expect(street.merge && street.limitSky && street.lowest == 2.5 && street.highest == 6)
        #expect(street.watchHeight == -0.5)
        let radio = map.cameraZones[75]
        #expect(radio.cutOnEntry && radio.cutOnExit)
        guard case .fixed(let yaw, let pitch) = radio.view else {
            Issue.record("Expected a fixed camera at the radio.")
            continue
        }
        #expect(abs(yaw + 57 * .pi / 128) < 0.0001)
        #expect(abs(pitch - 22 * .pi / 128) < 0.0001)
        #expect(map.chunks == expected.chunks)
        #expect(map.instances == expected.objects)
        #expect(Set(map.batches.map(\.texture)).count == expected.pages)
        // The courtyard shares six textures with the rest, but it can disappear on its own. So can every sector of the
        // whole town.
        let shared = location == .opening ? 6 : location == .town ? 408 : 0
        #expect(map.batches.count == expected.pages + shared)
        if location == .cafe {
            // The things that the story takes away or changes. They stand in the café from the start.
            let parts = map.props.filter { MapProp.Kind.start.contains($0.kind) }.flatMap(\.batches)
            #expect(parts.reduce(0) { $0 + ($1.corners.count + $1.overlays.count) / 3 } == 550)
        }
        #expect(map.foliage?.sprites.count == expected.sprites)
        #expect(map.triangles == expected.triangles)
        let page = try #require(map.batches.first { $0.texture == expected.texture })
        #expect(!page.corners.isEmpty)
        // Nine tiles far from the café lean over their neighbors by 2 cm.
        #expect(sharedGround(of: map.batches).count == (location == .town ? 80 : 0))
        #expect(
            map.batches.allSatisfy { batch in
                batch.corners.count.isMultiple(of: 3) && batch.overlays.count.isMultiple(of: 3)
                    && (batch.corners + batch.overlays).allSatisfy {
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
                $0.z == -265 - 2 / 256 && (1.19...1.82).contains($0.y)
            }
            #expect(posters.filter { (2.47...2.96).contains($0.x) }.count == 6)
            #expect(posters.filter { (4.39...4.88).contains($0.x) }.count == 6)
            // Two notices on the back wall have no gap at all.
            #expect(
                decals.filter { $0.x == 7 && (1.69...2).contains($0.y) && (-270.64 ... -269.66).contains($0.z) }.count
                    == 12)
        } else if location == .town {
            try checkBachmanSign(map)
            let glass = map.batches.filter { $0.texture == "THR1202H" }.flatMap(\.overlays)
            let paneX: Float = 5683 / 256
            #expect(glass.contains { $0.position.x == paneX && (-55.35 ... -54.07).contains($0.position.z) })
            #expect(
                map.batches.contains { batch in
                    batch.texture == expected.texture && batch.corners.contains { $0.position.x == paneX }
                })

            // THR2202 and THR2203 overlap by 24 disc units at the fence.
            // Both pavement rows must reach the seam without crossing it.
            let pavement = map.batches.filter { $0.texture == "THR0001F" }.flatMap(\.corners)
            var before = false, after = false
            for i in stride(from: 0, to: pavement.count, by: 3) {
                let p = pavement[i..<i + 3].map(\.position)
                guard p.allSatisfy({ $0.y == 38 / 256 && (-11 ... -8).contains($0.x) }) else { continue }
                let z = p.map(\.z)
                let lo = try #require(z.min()), hi = try #require(z.max())
                #expect(!(lo < -24 && hi > -24))
                if hi == -24 && lo < -24 { before = true }
                if lo == -24 && hi > -24 { after = true }
            }
            #expect(before && after)
        }
    }
}

@Test(.needsDisc) func nightmareSharesNoGround() throws {
    let map = try TestDisc.library().map(.opening)
    let change = try #require(map.nightmare)
    let kept = map.batches.indices.filter { !change.removed.contains($0) }.map { map.batches[$0] }

    #expect(sharedGround(of: map.batches) == [])
    #expect(sharedGround(of: kept + change.batches) == [])
}

@Test func signedOriginsAndFixedPointTransforms() throws {
    let chunk = try MapChunk(MapChunkFixture().encode())
    let instance = try #require(chunk.instances.first)
    #expect(instance.external)
    #expect(instance.name == "A")
    #expect(instance.transform.point([1, 2, 3]) == SIMD3<Float>(-38, 2, 242))
    let unknownModel = MapChunkFixture(modelIndex: 1).encode()
    #expect(throws: FormatError.self) { try MapChunk(unknownModel) }
}

/// A level triangle of the ground.
private struct GroundFace {
    let points: [SIMD2<Float>]
    let low, high: SIMD3<Float>

    init?(_ corners: ArraySlice<MapScene.Corner>) {
        let positions = corners.map(\.position)
        points = positions.map { SIMD2($0.x, $0.z) }
        low = positions.reduce(positions[0], simd_min)
        high = positions.reduce(positions[0], simd_max)
        // From the café's sunken road to the lawns.
        guard low.y > -0.2, high.y < 0.3, high.y - low.y < 0.001 else { return nil }
    }

    func contains(_ point: SIMD2<Float>) -> Bool {
        let sides = (0..<3).map { side -> Float in
            let start = points[side], way = points[(side + 1) % 3] - start, offset = point - start
            return way.x * offset.y - way.y * offset.x
        }
        return sides.allSatisfy { $0 > 0 } || sides.allSatisfy { $0 < 0 }
    }
}

/// Two posters hang on a wall of the gun shop under the mall without a gap. The original shows them, and a depth buffer
/// would make them flicker. See ``FlushFaces``.
@Test(.needsDisc) func postersOfTheGunShopLieOnTheWall() throws {
    let map = try TestDisc.map(.mall), posters: [ClosedRange<Float>] = [113.2...113.8, 118.2...118.8]
    for place in posters {
        let found = map.batches.filter { $0.texture == "SPUM501F" }.flatMap { batch in
            (0..<batch.corners.count / 3).filter { triangle in
                batch.corners[triangle * 3..<triangle * 3 + 3].allSatisfy {
                    $0.position.z == -146 && place.contains($0.position.x) && (1.5...2.7).contains($0.position.y)
                }
            }.map { batch.depths[$0] }
        }
        #expect(!found.isEmpty && found.allSatisfy { $0 == -1 }, "\(place)")
    }
}

/// A face lies on another one only if it is smaller, within it, and looks the same way.
@Test func smallFacesLieOnLargerOnes() {
    func face(
        _ size: Float, at place: SIMD3<Float> = .zero, batch: Int, depth: Int = 0, isBack: Bool = false
    ) -> FlushFaces.Face {
        let half = size / 2, side: Float = isBack ? -1 : 1
        let corners: [SIMD3<Float>] = [[-half, -half, 0], [half, -half, 0], [-half, half, 0], [half, half, 0]]
        return FlushFaces.Face(
            batch: batch, triangles: 0..<2, depth: depth, corners: corners.map { $0 * [side, 1, 1] + place })
    }
    func found(_ faces: FlushFaces.Face...) -> [Int] { FlushFaces.find(in: faces).map(\.batch) }

    let wall = face(3, batch: 0)
    #expect(found(wall, face(0.5, batch: 1)) == [1] && found(face(0.5, batch: 1), wall) == [1])
    // Across the border between two cells of the search.
    #expect(found(face(3, at: [4, 0, 0], batch: 0), face(0.5, at: [4, 0, 0], batch: 1)) == [1])
    // Over the seam of two parts of a wall.
    #expect(found(wall, face(0.5, at: [1.6, 0, 0], batch: 1), face(3, at: [3, 0, 0], batch: 2)) == [1])
    // Next to larger ones, which touch its corners.
    #expect(found(wall, face(0.5, at: [1.75, 0, 0], batch: 1), face(3, at: [3.5, 0, 0], batch: 2)).isEmpty)
    // It reaches over the edge by less and by more than the margin.
    #expect(found(wall, face(0.5, at: [1.27, 0, 0], batch: 1)) == [1])
    #expect(found(wall, face(0.5, at: [1.3, 0, 0], batch: 1)).isEmpty)
    // Apart from it, its back, as large as it, and already in another layer.
    #expect(found(wall, face(0.5, at: [0, 0, 0.01], batch: 1)).isEmpty)
    #expect(found(wall, face(0.5, batch: 1, isBack: true)).isEmpty)
    #expect(found(wall, face(3, batch: 1)).isEmpty)
    #expect(found(wall, face(0.5, batch: 1, depth: 2)).isEmpty)
}

/// Places where two ground tiles share a strip at the same height, so that the picture flickers between them.
func sharedGround(of batches: [MapScene.Batch]) -> [SIMD3<Float>] {
    /// A strip along a border is between one disc unit and 10 cm wide. Two corners may share a square of 2 cm.
    let widths = Float(1.0 / 256)...0.1, samples = 7
    var cells = [SIMD2<Int>: [GroundFace]]()
    for corners in batches.map(\.drawnCorners) {
        for start in stride(from: 0, to: corners.count, by: 3) {
            guard let face = GroundFace(corners[start..<start + 3]) else { continue }

            let low = SIMD2(Int((face.low.x / 4).rounded(.down)), Int((face.low.z / 4).rounded(.down)))
            let high = SIMD2(Int((face.high.x / 4).rounded(.down)), Int((face.high.z / 4).rounded(.down)))
            for x in low.x...high.x {
                for z in low.y...high.y { cells[SIMD2(x, z), default: []].append(face) }
            }
        }
    }

    var places = [SIMD3<Float>]()
    for faces in cells.values {
        for (index, face) in faces.enumerated() {
            for other in faces[(index + 1)...] where abs(face.low.y - other.low.y) < 0.001 {
                let low = simd_max(face.low, other.low), size = simd_min(face.high, other.high) - low
                guard widths.contains(min(size.x, size.z)), max(size.x, size.z) > widths.upperBound else { continue }

                for sample in 1...samples {
                    let place = low + size * (Float(sample) / Float(samples + 1))
                    let point = SIMD2(place.x, place.z)
                    if face.contains(point), other.contains(point) { places.append(place) }
                }
            }
        }
    }

    return places
}

// THR0002 has two coincident quads for the wide part of the Bachman Rd sign.
// Only the west-facing triangles should sample the lettering.
private func checkBachmanSign(_ map: MapScene) throws {
    let batch = try #require(map.batches.first { $0.texture == "THR8101F" })
    let lettering = try batch.atlas.uv(96, 48, 10)
    let backing = try batch.atlas.uv(160, 161, 11)
    var west = [MapScene.Corner](), east = [MapScene.Corner]()
    for i in stride(from: 0, to: batch.corners.count, by: 3) {
        let triangle = batch.corners[i..<i + 3]
        guard
            triangle.allSatisfy({ corner in
                let p = corner.position
                return p.x == 4213 / 256 && (2.3...2.63).contains(p.y) && (-105.28 ... -104.31).contains(p.z)
            })
        else { continue }
        let p = triangle.map(\.position)
        let normal = simd_cross(p[1] - p[0], p[2] - p[0])
        if normal.x < 0 { west += triangle }
        if normal.x > 0 { east += triangle }
    }
    #expect(west.count == 6 && east.count == 6)
    #expect(west.contains { $0.uv == lettering })
    #expect(east.contains { $0.uv == backing })
}

@Test func cameraRoadFieldsAndBounds() throws {
    let road = 0x3d0
    var map = AssetBytes(count: road + 2 * 24)
    map.write(UInt8(0b1101_1010), at: road + 16)  // Merge, require enemy, limit sky, allow front, entry cut.
    map.write(UInt8(0b010_010_11), at: road + 17)  // Distance, event, outdoor.
    map.write(Int8(-16), at: road + 18)
    map.write(Int8(32), at: road + 19)
    map.write(Int8(-24), at: road + 20)
    map.write(UInt8(0x20), at: road + 21)  // Fixed camera
    map.write(Int8(-32), at: road + 22)
    map.write(Int8(64), at: road + 23)
    map.write(UInt8(1), at: road + 24 + 16)  // End of table
    let zones = try CameraZone.decode(map.data)
    try #require(zones.count == 1)
    let zone = zones[0]
    #expect(zone.merge && zone.limitSky && zone.requiresEnemy && !zone.excludesEnemy)
    #expect(zone.cutOnEntry && !zone.cutOnExit && !zone.excludeFront)
    #expect(zone.size == .outdoor && zone.elevation == .distance && zone.priority == .event)
    // The limits stay the wrong way round if the disc has them so.
    #expect(zone.lowest == 1 && zone.highest == -2 && zone.watchHeight == 1.5)
    guard case .fixed(let yaw, let pitch) = zone.view else {
        Issue.record("Expected a fixed camera.")
        return
    }
    #expect(yaw == .pi / 2 && pitch == .pi / 4)
    #expect(throws: FormatError.self) { try CameraZone.decode(map.data.dropLast()) }
    map.write(UInt8(0x1c), at: road + 17)  // Priority 7 is undefined.
    #expect(throws: FormatError.self) { try CameraZone.decode(map.data) }
}

@Test func collisionEdgeReferencesAndPackedDirection() throws {
    let header = 0x54
    let vertices = 48, floor = vertices + 12, edge = floor + 12
    var map = AssetBytes(count: header + edge + 10)
    map.write(UInt8(2), at: header + 8)  // Two vertices, one floor and one edge.
    map.write(UInt8(1), at: header + 9)
    map.write(UInt8(1), at: header + 10)
    map.write(UInt32(vertices), at: header + 12)
    map.write(UInt32(floor), at: header + 16)
    map.write(UInt32(edge), at: header + 20)
    map.write(Int16(-256), at: header + vertices + 6)
    map.write(UInt8(3), at: header + floor + 6)  // Solid material
    map.write(UInt16(0xbfff), at: header + edge)  // Trigger high bits 10, axis -1
    map.write(UInt16(0x4002), at: header + edge + 2)  // Trigger low bits 01, axis 2
    map.write(UInt8(1), at: header + edge + 7)
    map.write(UInt8.max, at: header + edge + 9)  // Open right side
    let grid = try IPDRayGrid(map.data)
    let shape = try #require(grid.shapes.first)
    #expect(shape.end.x == -256 && shape.material == 3 && shape.solid)
    #expect(shape.trigger == 9 && shape.split?.axis == [-1, 2])
    map.write(UInt8(1), at: header + edge + 9)  // Missing second floor
    #expect(throws: FormatError.self) { try IPDRayGrid(map.data) }
    map.write(UInt8.max, at: header + edge + 9)
    map.write(UInt8(2), at: header + edge + 7)  // Missing third vertex
    #expect(throws: FormatError.self) { try IPDRayGrid(map.data) }
}

@Test func rejectsTruncatedStreetCollision() {
    #expect(throws: FormatError.self) { try IPDRayGrid(Data(count: 0x54)) }
    let gridOffset = 0x54
    let headerSize = 0x30
    var truncated = AssetBytes(count: gridOffset + headerSize)
    // The header fits, but the only polygon starts exactly at EOF.
    truncated.write(UInt8(1), at: gridOffset + 10)
    truncated.write(UInt32(headerSize), at: gridOffset + 20)
    #expect(throws: FormatError.self) { try IPDRayGrid(truncated.data) }
}

@Test func openingRejectsTruncatedTracks() {
    #expect(throws: FormatError.self) {
        try OpeningTrack(
            dms: Data(), animation: Data(), overlay: Data(), texts: MapMessages(Data()), font: Data(), bank: Data(),
            baseBank: Data(), sprites: Data(), flame: Data())
    }
    var header = AssetBytes(count: 44)
    header.write(UInt32(255), at: 24)  // HERO track points beyond the file
    #expect(throws: FormatError.self) {
        try OpeningTrack(
            dms: header.data, animation: Data(), overlay: Data(), texts: MapMessages(Data()), font: Data(),
            bank: Data(),
            baseBank: Data(), sprites: Data(), flame: Data())
    }
}

@Test func rejectsMalformedCameraTables() {
    let table = 0x3d0
    let rowSize = 24
    let flags = 16
    let view = 21
    var overlay = AssetBytes(count: table + 2 * rowSize)
    #expect(throws: FormatError.self) { try CameraZone.decode(overlay.data) }
    overlay.write(UInt8(1), at: table + rowSize + flags)  // End marker
    overlay.write(UInt8(0xf0), at: table + view)  // Unknown camera mode
    #expect(throws: FormatError.self) { try CameraZone.decode(overlay.data) }
}

@Test func truncatedOpeningEventsAndSound() {
    #expect(throws: FormatError.self) { try MapEvent.decodeCrashSite(Data(repeating: 0, count: 48)) }
    let bank = Data(repeating: 0, count: 256)
    #expect(throws: FormatError.self) { try StorySounds(map: bank, base: bank, cues: StorySounds.Cue.crashSite) }
    #expect(throws: FormatError.self) { try SoundBank(bank) }
}

@Test(.needsDisc)
func openingMedia() throws {
    let map = try TestDisc.map(.opening)
    let media = try #require(map.media)
    #expect(media.frames.count == 119)
    #expect(media.voices.map(\.count) == [55, 28, 27, 30, 39].map { 44 + $0 * 2016 * 4 })
    // FFmpeg 7.1 psxstr -> rgb24. Mean red in each 52-line band,
    // allowing two levels for IDCT, chroma and RGB rounding differences.
    let checks: [Int: [Double]] = [
        0: [222.5, 218.4, 217.7, 211.2], 45: [213.1, 211.9, 211.9, 196.6],
        90: [142.9, 171.5, 179.7, 159.1], 118: [254, 254, 254, 254],
    ]
    for (index, frame) in media.frames.enumerated() {
        let pixels = try MDEC.decode(frame)
        #expect(pixels.count == 320 * 208 * 4)
        if let means = checks[index] {
            for band in 0..<4 {
                let start = band * 16640 * 4
                let red = stride(from: start, to: start + 16640 * 4, by: 4).reduce(0) { $0 + Int(pixels[$1]) }
                #expect(abs(Double(red) / 16640 - means[band]) < 2)
            }
        }
    }
}

@Test func invalidMovieData() {
    #expect(throws: FormatError.self) { try MDEC.decode(Data()) }
    #expect(throws: FormatError.self) { try MDEC.decode(Data([0, 0, 0, 56, 1, 0, 2, 0, 0, 0])) }
}
