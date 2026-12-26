import Foundation
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets

/// A mesh header followed by its normal records.
private struct NormalFixture {
    static let headerSize = 24
    var records: [(x: Int8, y: Int8, z: Int8, run: UInt8)]

    func data(base: Int = 0) -> Data {
        var bytes = Data(repeating: 0, count: base + Self.headerSize)
        bytes[base + 2] = UInt8(records.count)
        // The pointer to the records is relative to the file, not to the header.
        bytes[base + 16] = UInt8(Self.headerSize)
        for record in records {
            bytes.append(contentsOf: [
                UInt8(bitPattern: record.x), UInt8(bitPattern: record.y),
                UInt8(bitPattern: record.z), record.run,
            ])
        }
        return bytes
    }
}

/// How the corners' normals lie against the faces they are drawn on.
private struct Facing {
    /// Some packets repeat a point. Rounding gives those slivers an area and a meaningless direction,
    /// far below this one, in square metres.
    private static let smallestArea: Float = 1e-6

    var outward = 0, inward = 0

    var share: Double { Double(outward) / Double(max(1, outward + inward)) }

    mutating func add(normals: [SIMD3<Float>], positions: [SIMD3<Float>]) {
        for start in stride(from: 0, to: positions.count, by: 3) {
            let p = positions[start..<start + 3].map { $0 }
            let face = simd_cross(p[1] - p[0], p[2] - p[0])
            guard simd_length(face) / 2 > Self.smallestArea else { continue }

            for normal in normals[start..<start + 3] {
                if simd_dot(normal, face) > 0 { outward += 1 } else { inward += 1 }
            }
        }
    }
}

private func isUnit(_ normal: SIMD3<Float>) -> Bool { abs(simd_length(normal) - 1) < 0.001 }

@Test func normalRunsFillConsecutiveSlots() throws {
    let fixture = NormalFixture(records: [(0, 127, 0, 2), (-127, 0, 0, 0), (0, 0, -64, 1)])
    let expected: [SIMD3<Float>] = [[0, -1, 0], [0, -1, 0], [0, 0, 1]]

    #expect(try MeshNormals(fixture.data(), header: 0, isBody: false).slots == expected)
    #expect(try MeshNormals(fixture.data(base: 40), header: 40, base: 40, isBody: false).slots == expected)
}

@Test func rejectsBrokenNormals() {
    let whole = NormalFixture(records: [(0, 127, 0, 1)]).data()
    #expect(throws: FormatError.self) { try MeshNormals(whole.dropLast(), header: 0, isBody: false) }
}

/// func_8005AA08 lights every record of a body once and reads no run.
@Test func recordsOfBodiesFillOneSlot() throws {
    let fixture = NormalFixture(records: [(0, 127, 0, 2), (-127, 0, 0, 0), (0, 0, -64, 1)])
    #expect(
        try MeshNormals(fixture.data(), header: 0, isBody: true).slots == [[0, -1, 0], [1, 0, 0], [0, 0, 1]])
}

/// Some faces of the later maps have no direction. They get light from everywhere alike.
@Test func keepsEmptyNormals() throws {
    let empty = NormalFixture(records: [(0, 0, 0, 1)]).data()
    #expect(try MeshNormals(empty, header: 0, isBody: false).slots == [.zero])
}

@Test(.needsDisc, arguments: TestDisc.locations)
func mapNormalsFaceOutward(location: Location) throws {
    let map = try TestDisc.map(location, loadStory: false)
    var facing = Facing()
    for corners in map.batches.flatMap({ [$0.corners, $0.overlays] }) {
        #expect(corners.allSatisfy { isUnit($0.normal) || location == .town && $0.normal == .zero })
        facing.add(normals: corners.map(\.normal), positions: corners.map(\.position))
    }
    // The disc smooths some normals around sharp edges, past the plane of a thin face.
    #expect(facing.share > 0.995, "\(facing)")
}

@Test(.needsDisc)
func characterNormalsFollowTheirJoints() throws {
    let library = try TestDisc.library()
    for name in library.names {
        let model = try library.model(name)
        #expect(model.points.allSatisfy { isUnit($0.normal) }, "\(name)")
    }

    // Idle and a running stride. Seams between limbs fold, so some faces turn away from their normals.
    let hero = try library.model("HERO")
    for frame in [503, 34] {
        let pose = hero.motion.pose(PoseSample(frame: frame))
        let unitsPerMetre: Float = 256
        let positions = hero.points.map { pose[$0.joint].point($0.local) / unitsPerMetre }
        var posed = Facing(), unposed = Facing()
        posed.add(normals: hero.points.map { pose[$0.joint].basis * $0.normal }, positions: positions)
        unposed.add(normals: hero.points.map(\.normal), positions: positions)
        #expect(posed.share > 0.9, "\(posed)")
        #expect(unposed.share < 0.8, "Without their joints' rotation the normals would not fit: \(unposed)")
    }
}

/// A face of a body lies within one joint or between two. Those within one fit their normals in every pose.
@Test(.needsDisc)
func bodyNormalsFitTheirFaces() throws {
    let library = try TestDisc.library()
    var facing = Facing(), turnedFaces = 0, faces = 0
    for name in library.names {
        let points = try library.model(name).points
        for start in stride(from: 0, to: points.count, by: 3) {
            let triangle = points[start..<start + 3]
            guard triangle.allSatisfy({ $0.joint == triangle[start].joint }) else { continue }

            var face = Facing()
            face.add(normals: triangle.map(\.normal), positions: triangle.map { $0.local / 256 })
            faces += 1
            if face.inward == 3 { turnedFaces += 1 }
            facing.outward += face.outward
            facing.inward += face.inward
        }
    }
    // The disc smooths some of them around hems and folds.
    #expect(facing.share > 0.98, "\(facing)")
    #expect(turnedFaces * 100 < faces, "\(turnedFaces) of \(faces)")
}

@Test(.needsDisc)
func skinNormalsPointOutward() throws {
    let hero = try TestDisc.library().model("HERO")
    let pose = hero.motion.pose(PoseSample(frame: 503))
    let outward = OutwardNormals(hero.points, pose: hero.motion.pose(PoseSample(frame: 0))).normals
    #expect(outward.count == hero.points.count && outward.allSatisfy(isUnit))

    let positions = hero.points.map { pose[$0.joint].point($0.local) }
    for start in stride(from: 0, to: positions.count, by: 3) {
        let side = simd_cross(positions[start + 1] - positions[start], positions[start + 2] - positions[start])
        for i in start..<start + 3 {
            let basis = pose[hero.points[i].joint].basis, limit = -0.3 * simd_length(side)
            let wasInward = simd_dot(basis * hero.points[i].normal, side) < limit
            #expect(wasInward || simd_dot(basis * outward[i], side) >= limit, "Corner \(i) faced outward before.")
        }
    }
}

/// Under a light for every pixel, a corner that turns away from its own triangle shows as a black wedge. The disc smooths
/// some normals around hems and folds that far.
@Test(.needsDisc)
func litNormalsFitTheirTriangles() throws {
    let assets = try TestDisc.combatAssets()
    for model in [assets.monsterCybil.model, assets.hero] {
        let pose = model.motion.pose(PoseSample(frame: 0))
        let normals = OutwardNormals(model.points, pose: pose).normals
        var authored = 0, corrected = 0
        for start in stride(from: 0, to: model.points.count, by: 3) {
            let points = model.points[start..<start + 3].map { pose[$0.joint].point($0.local) }
            let side = simd_cross(points[1] - points[0], points[2] - points[0])
            guard simd_length(side) > 0 else { continue }

            for i in start..<start + 3 {
                let basis = pose[model.points[i].joint].basis
                if simd_dot(basis * model.points[i].normal, side) <= 0 { authored += 1 }
                if simd_dot(basis * normals[i], side) <= 0 { corrected += 1 }
            }
        }
        #expect(authored > 40 && corrected == 0, "\(model.name): \(authored) → \(corrected)")
    }
}

/// Five triangles meet between Harry's back pockets. The run of a record there, taken for one of a map, moved the normals
/// of his hips to other corners, and a bright patch showed on the pocket.
@Test(.needsDisc)
func hipsHaveTheirOwnNormals() throws {
    let hero = try TestDisc.library().model("HERO")
    let pose = hero.motion.pose(PoseSample(frame: 0))
    // The object of the hips: its joint, and the point in 1/256 m.
    let hips = 11, seat: SIMD3<Float> = [0, 43, 30]
    for skin in [hero.skin, hero.litSkin()] {
        let corners = try #require(skin.parts.first).corners
        let leans = stride(from: 0, to: corners.count, by: 3).flatMap { start -> [Float] in
            let triangle = corners[start..<start + 3], points = triangle.map { pose[$0.joint].point($0.point) }
            let side = simd_cross(points[1] - points[0], points[2] - points[0])
            guard simd_length(side) > 0 else { return [] }

            return triangle.filter { $0.joint == hips && $0.point == seat }.map {
                simd_dot(pose[hips].basis * $0.normal, simd_normalize(side))
            }
        }
        #expect(leans.count == 5 && leans.allSatisfy { $0 > 0.9 }, "\(leans)")
    }
}

/// The original light reads the normals as the disc has them.
@Test(.needsDisc)
func skinKeepsTheNormalsOfTheDisc() throws {
    let hero = try TestDisc.library().model("HERO")
    let body = try #require(hero.skin.parts.first).corners
    let authored = hero.points.indices.filter { index in !hero.hands.values.contains { $0.contains(index) } }
    #expect(body.map(\.normal) == authored.map { hero.points[$0].normal })
}

/// The wings of the Incubus are sheets whose two sides share the normals of the disc, so nothing may turn them over.
/// A scene that lets light through its body has them among the other faces: WorldGfx_CharaModelTransparentSet of the PAL
/// disc, 0x8003ceb0, sets the STP bit in all 16 rows of the palettes.
@Test(.needsDisc)
func incubusWingsAreSheets() throws {
    let model = try TestDisc.library().model("BOS"), wings = Set(11...16)
    let blending = model.blendingSkin.parts.flatMap(\.corners)
    #expect(blending.count == 547 * 3 && Set(blending.map(\.joint)).isSuperset(of: wings))

    let authored = model.skin.parts.flatMap(\.corners), lit = model.litSkin().parts.flatMap(\.corners)
    let pairs = zip(authored, lit).filter { wings.contains($0.0.joint) }
    #expect(pairs.count > 100 && pairs.allSatisfy { $0.0.normal == $0.1.normal })
}

/// Faces that span two joints need a pose that the body shows. Those of Kaufmann's sleeves turn inwards in his first one.
@Test(.needsDisc)
func litNormalsFollowThePose() throws {
    let kaufmann = try #require(try TestDisc.map(.nowhere, loadStory: false).incubusEnding).kaufmann
    func normals(_ frame: Int) -> [SIMD3<Float>] {
        kaufmann.litSkin(posed: PoseSample(frame: frame)).parts.flatMap(\.corners).map(\.normal)
    }
    let first = normals(0), later = normals(40)
    let changed = zip(first, later).filter { simd_dot($0, $1) < 0 }.count
    #expect(first.count == later.count && changed > 0 && changed < first.count / 4, "\(changed)")
}
