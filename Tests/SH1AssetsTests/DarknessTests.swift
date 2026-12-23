import Foundation
import SH1TestSupport
import Testing
@testable import SH1Assets

// SLES-01514 MAP0_S00 at 0x800e1858 and 0x800e18a0, read independently of the Swift decoder.
@Test(.needsDisc)
func darknessTables() throws {
    let path = try #require(try TestDisc.library().map(.opening).opening).darknessPath
    let alley = [
        (-372736, 995328, 0), (-372736, 946176, 76250), (-385024, 937984, 99200), (-409600, 937984, 143700),
        (-421888, 929792, 166600), (-446464, 929792, 204800),
    ]
    #expect(path.alley == alley.map { DarknessPath.Point(x: $0.0, z: $0.1, progress: $0.2) })
    #expect(
        path.courtyard == [
            DarknessPath.Point(x: -1_105_920, z: 1_048_576, progress: 0),
            DarknessPath.Point(x: -1_105_920, z: 1_044_480, progress: 81_920),
        ])
}

@Test func darknessTablesMustRise() {
    #expect(throws: FormatError.self) { try DarknessPath(overlay: Data()) }
    #expect(throws: FormatError.self) { try DarknessPath(overlay: Data(count: 0x20000)) }
}

// BG_ETC.TIM rows 104 to 111 hold the palettes. Entry 0 is the brightest and entry 15 is black.
@Test(.needsDisc)
func rainSpritePixels() throws {
    let sprites = try #require(try TestDisc.library().map(.opening).opening).rainSprites
    try #require(sprites.rgba.count == sprites.width * sprites.height * 4)
    func pixel(_ x: Int, _ y: Int, palette: Int) -> [UInt8] {
        let p = ((palette * RainSprites.cell + y) * sprites.width + x) * 4
        return Array(sprites.rgba[p..<p + 4])
    }

    // The drop grows from black at its tail to the full color at its head.
    #expect(pixel(3, 0, palette: 0) == [0, 0, 0, 255] && pixel(3, 15, palette: 0) == [216, 216, 232, 255])
    #expect(pixel(3, 15, palette: 7) == [128, 128, 144, 255])
    // The splash is a ring of entry 8 on black, 11 rows from the top to the bottom.
    #expect(pixel(24, 1, palette: 0) == [80, 80, 96, 255] && pixel(24, 7, palette: 0) == [0, 0, 0, 255])
    #expect(pixel(18, 7, palette: 2) == [72, 72, 88, 255])
}

@Test(.needsDisc)
func darknessSounds() throws {
    let track = try #require(try TestDisc.library().map(.opening).opening)
    // Tones 10 and 12 of MAP000.VAB: notes 58 and 60 against centers 93 and 89, with shifts 99 and 57.
    #expect(track.darkness.sampleRate == 6107 && track.rain.sampleRate == 8475)
    #expect(track.darkness.samples.contains { abs(Int($0)) > 1000 })
    #expect(track.rain.samples.contains { abs(Int($0)) > 1000 })
}

// FLAME.TIM holds a flame of ten steps on black. Sound 1356 is tone 5 of MAP000.VAB.
@Test(.needsDisc)
func lighterAssets() throws {
    let track = try #require(try TestDisc.library().map(.opening).opening)
    let rgba = track.flame.rgba
    try #require(rgba.count == FlameSprite.size * FlameSprite.size * 4)
    func pixel(_ x: Int, _ y: Int) -> [UInt8] {
        let p = (y * FlameSprite.size + x) * 4
        return Array(rgba[p..<p + 4])
    }
    // Entry 0 is black. Entry 9 is RGB555 (18, 11, 3).
    #expect(pixel(0, 0) == [0, 0, 0, 255] && pixel(63, 63) == [0, 0, 0, 255])
    #expect(pixel(28, 34) == [144, 88, 24, 255])

    #expect(track.lighter.samples.contains { abs(Int($0)) > 1000 })
    #expect(track.pages(from: OpeningTrack.darkerMessage) == ["That's strange,\nit's getting darker."])
    #expect(track.pages(from: OpeningTrack.lighterMessage) == ["......better than nothing,\nI guess."])
}
