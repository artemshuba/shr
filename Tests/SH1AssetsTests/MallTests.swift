import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets

// The numbers come from BG/SPU0203.IPD, BG/SPU0303.IPD and VIN/MAP4_S03.BIN, read with a separate Python script.

/// The hall of the Twinfeeler goes over two sectors. Their buffers place 41 and 35 models, and the overlay adds the
/// whole wall and the rifle.
@Test(.needsDisc) func mallMap() throws {
    let map = try TestDisc.map(.mall, loadStory: false)
    #expect(map.chunks == 2 && map.instances == 41 + 35 + 2 && map.triangles == 4298)
    #expect(
        Set(map.batches.map(\.texture)) == [
            "SPRG2F", "SPUG1F", "SPUG3F", "SPUM501F", "SPUM502F", "SPUM601F", "SPUM602F",
        ])
    #expect(map.foliage == nil && map.opening == nil && map.nightmare == nil && map.props.isEmpty)
    // The fight has its music without the story.
    #expect(map.songs.map(\.number) == [33])
    #expect(MapMusic.silence(at: .mall).reverbDepth == 60)

    // Nothing but Harry's flashlight lights it.
    #expect(map.lamp == nil && Location.mall.isDark && Location.mall.isArena && !Location.places.contains(.mall))

    let zone = try #require(map.cameraZones.first { $0.id == 29 })
    #expect(zone.trigger.low == [112, -146] && zone.trigger.high == [132, -134.1875])
    #expect(zone.lowest == 3.1875 && zone.highest == 3.1875 && zone.watchHeight == -4)
}

/// The checksums of the 24 pairs of animations, of the tables of the larva, of the colors of its dust and of the joints
/// that throw it up.
@Test(.needsDisc) func twinfeelerTables() throws {
    let map = try TestDisc.library().file("VIN/MAP4_S03.BIN")
    func checksum(_ start: Int, _ count: Int) -> UInt32 {
        map[start..<start + count].reduce(0) { $0 &* 31 &+ UInt32($1) }
    }
    #expect(map.u32(0x1e8) == 0x800d_7cd0)
    #expect(checksum(0x118bc, 48 * 16) == 0xbc5f_811c && checksum(0x11bbc, 0x214) == 0xf633_f421)
    #expect(checksum(0x11484, 1024) == 0x5570_cea0 && checksum(0x129c, 80) == 0xa135_6d30)

    let boss = try TestDisc.combatAssets().twinfeeler
    #expect(boss.model.jointCount == 53 && boss.crossings.count == 16)
    #expect(boss.crossings[0] == .init(joint: 30, height: -25) && boss.crossings[15] == .init(joint: 50, height: -28))
    #expect(
        [1, 64, 128, 255].map { boss.dust[$0] } == [[1, 1, 0], [85, 68, 52], [170, 136, 104], [255, 218, 173]])
    #expect(boss.arena.origin == [30080, 35840] && boss.arena.size == [1536, 819] && boss.bodies == [11, 2, 4, 6])
    #expect(Array(boss.neighbors.prefix(6)) == [0, 1, 2, 1, 2, 5])

    // It cannot come up in the corners, nor under the block in the middle.
    let closed = (0..<TwinfeelerAssets.columns).flatMap { column in
        (0..<TwinfeelerAssets.rows).filter { !boss.isOpen(column: column, row: $0) }.map { SIMD2(column, $0) }
    }
    #expect(closed == [[0, 0], [0, 4], [2, 2], [2, 3], [3, 2], [3, 3], [4, 2], [4, 3], [8, 0], [8, 4]])
}

/// Rows 0 to 31 of its keys show more and more parts, rows 32 to 72 fewer.
@Test(.needsDisc) func twinfeelerComesOutOfTheFloor() throws {
    let boss = try TestDisc.combatAssets().twinfeeler
    func parts(_ key: Int) -> Int {
        let pose = EnemyPose(
            model: boss.model, sample: PoseSample(frame: key), position: .zero, yaw: 0)
        return boss.characterPose(pose, key: key).variants.count
    }
    let rising = (0..<32).map(parts), sinking = (32..<73).map(parts)
    #expect(zip(rising, rising.dropFirst()).allSatisfy { $0 <= $1 } && rising[0] < rising[31])
    #expect(zip(sinking, sinking.dropFirst()).allSatisfy { $0 >= $1 } && sinking[0] > sinking[40])
}
