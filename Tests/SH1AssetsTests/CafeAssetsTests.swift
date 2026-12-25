import Foundation
import SH1TestSupport
import Testing
import simd
@testable import SH1Assets

// Values from the PAL files themselves, read apart from SHR.
@Test(.needsDisc)
func cafeTalkTrack() throws {
    let track = try #require(try TestDisc.map(.cafe).cafe).talk

    // The last picture is where control returns after Cybil has left.
    let end = try #require(track.place(of: "HERO", at: 308 * 4096))
    let position = SIMD3<Float>(489 / 256, 0, -69136 / 256), yaw = Float(-1934) * .pi / 2048
    #expect(simd_distance(end.position, position) < 1e-4 && abs(end.yaw - yaw) < 1e-4)

    // A character is found by the first four letters of its name.
    #expect(track.place(of: "SIBYL", at: 0) != nil && track.place(of: "BIRD", at: 0) == nil)
    // Nothing moves from picture 0 to 26, and nothing blends across a cut.
    #expect(track.shot(at: 26 * 4096).eye == track.shot(at: 0).eye)
    let beforeCut = track.shot(at: 26 * 4096), afterCut = track.shot(at: 27 * 4096)
    #expect(simd_distance(beforeCut.eye, afterCut.eye) > 0.5)
    #expect(track.shot(at: 140 * 4096 + 2048).eye == track.shot(at: 140 * 4096).eye)
}

@Test(.needsDisc)
func cafeEvents() throws {
    let rows = try #require(try TestDisc.map(.cafe).cafe).events
    #expect(rows.count == 22 && rows.map(\.row) == Array(0..<22))
    #expect(rows[2].target == .movie(15) && rows[2].completeFlag == 39)
    #expect(rows[3].target == .cafe(.awakening) && rows[3].requiredFlag == 39 && rows[3].completeFlag == 40)
    #expect(rows[4].target == .cafe(.attack) && rows[4].requiredFlag == 43 && rows[4].completeFlag == 45)
    #expect(rows[5].target == .cafe(.aftermath) && rows[5].requiredFlag == 48)
    guard case .map(10, let entry, .door) = rows[6].target else {
        Issue.record("Unexpected door")
        return
    }
    // 0.4 m in front of the door, with his back to it.
    #expect(simd_distance(entry.position, [21.8, -56.5]) < 0.001 && rows[6].requiredFlag == 37)
    let items: [MapEvent.Target] = [.cafe(.knife), .cafe(.flashlight), .cafe(.map), .cafe(.radio)]
    #expect(rows[10...13].map(\.target) == items)
    #expect(rows[10...13].map(\.completeFlag) == [35, 36, 38, 37])
    #expect(rows[0].target == .cafe(.drink) && rows[1].target == .cafe(.drink))
    // SaveLocationId_Cafe
    #expect(rows[17].target == .save(place: 1))
    guard case .near(let knife) = rows[10].trigger, case .facing = rows[6].trigger else {
        Issue.record("Unexpected triggers")
        return
    }
    #expect(simd_distance(knife, [5.1, -274.1]) < 1)
}

@Test(.needsDisc)
func cafeLines() throws {
    let map = try TestDisc.map(.cafe), track = try #require(map.cafe), media = try #require(map.media)
    #expect(track.messages.count == 44 && track.messages.first?.duration == 2 && track.messages.last?.duration == 5)
    let instant = track.messages.enumerated().filter { $0.element.isInstant }.map { $0.offset + 16 }
    #expect(instant == [44, 46])
    let groups = track.messages.enumerated().filter { $0.element.endsGroup }.map { $0.offset + 16 }
    #expect(groups == [16, 17, 18, 25, 35, 43, 44, 45, 46, 49, 51, 55, 57, 58, 59])
    #expect(track.messages.allSatisfy { !$0.text.contains("{") && !$0.text.contains("\t") })
    #expect(track.pages(from: 72).count == 2 && track.pages(from: 68).count == 1)

    #expect(media.voices.count == 47 && media.voices.allSatisfy { $0.count > 44 })
    #expect([16, 43, 44, 45, 59, 63, 64, 69].map(CafeTrack.voice(of:)) == [0, 27, 43, 28, 42, 44, 45, 46])
}

@Test(.needsDisc)
func cafeMovie() throws {
    let media = try #require(try TestDisc.map(.cafe).media)
    #expect(media.frames.count == 257)
    #expect(try MDEC.decode(media.frames[128]).count == 320 * 208 * 4)
    // 305 sectors of 2016 stereo samples.
    let length = 44 + 305 * 2016 * 4
    #expect(media.soundtrack?.count == length)
    #expect(try #require(try TestDisc.map(.opening).media).soundtrack == nil)
}

@Test(.needsDisc)
func cybilShowsOnePairOfHands() throws {
    let cybil = try #require(try TestDisc.map(.cafe).cafe).cybil
    #expect(cybil.hands.keys.sorted() == [18, 19, 20, 21])
    #expect(cybil.pose(sample: .init(frame: 0)).variants == [18, 20])
    #expect(cybil.pose(sample: .init(frame: 91), hands: [18, 20, 21]).variants == [18, 20, 21])
    #expect(cybil.frameCount > 180)
}
