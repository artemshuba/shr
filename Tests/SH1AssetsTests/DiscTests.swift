import SH1TestSupport
import SHCore
import Foundation
import Testing
@testable import SH1Assets

@Test func rejectsTruncatedImages() {
    for data in [Data(), Data([69, 67, 77, 0, 60])] {
        #expect(throws: FormatError.self) { try Sectors(data) }
    }
}

@Test(.needsDisc)
func localImage() throws {
    let library = try TestDisc.library()
    #expect(library.fileCount == 2310)
    #expect(library.names.count == 48)
    var frames = 0
    for name in library.names {
        do {
            let model = try library.model(name)
            for frame in 0..<model.frameCount {
                let pose = model.positions(frame: frame)
                if pose.count != model.uvs.count
                    || pose.contains(where: {
                        !$0.x.isFinite || !$0.y.isFinite || !$0.z.isFinite
                    })
                {
                    Issue.record("Invalid pose for \(name) at frame \(frame)")
                    break
                }
                if frame + 1 < model.frameCount {
                    let mid = model.positions(sample: PoseSample(frame: frame, next: frame + 1, fraction: 0.5))
                    if mid.count != pose.count
                        || mid.contains(where: {
                            !$0.x.isFinite || !$0.y.isFinite || !$0.z.isFinite
                        })
                    {
                        Issue.record("Invalid interpolated pose for \(name) at frame \(frame)")
                        break
                    }
                }
                frames += 1
            }
            let first = model.positions(frame: 0)
            #expect(first.count == model.uvs.count)
            #expect(first.count > 0)
            #expect(model.atlas.unpacked().count == model.atlas.atlasWidth * model.atlas.atlasHeight * 4)
            if name == "HERO" {
                // The body with the two relaxed hands. Four more hands wait for a weapon, a run or the lighter.
                let hidden = model.hands.filter { ![17, 19].contains($0.key) }
                #expect(hidden.count == 4)
                #expect(model.triangles - hidden.values.reduce(0) { $0 + $1.count } / 3 == 608)
                #expect(model.jointCount == 18)
                #expect(model.frameCount == 568)
                #expect(first != model.positions(frame: 12))
                #expect(model.atlas.palettes == 15)
                let walk = model.positions(sample: PoseSample(frame: 6, next: 7, fraction: 0.5))
                #expect(walk != model.positions(frame: 6))
                #expect(walk != model.positions(frame: 7))
                let wrap = model.positions(sample: PoseSample(frame: 23, next: 1, fraction: 1))
                #expect(wrap == model.positions(frame: 1))
            }
        } catch { Issue.record("\(name): \(error.localizedDescription)") }
    }
    print("Checked \(frames) poses for \(library.names.count) models.")
}

@Test func paletteOrderAndTransparency() throws {
    // 4-bit TIM, one 16-entry palette. Indices 1 and 2 are red and blue.
    var tim = Data([
        16, 0, 0, 0, 8, 0, 0, 0,  // Magic and indexed format
        44, 0, 0, 0, 0, 0, 0, 0,  // Palette length and VRAM origin
        16, 0, 1, 0,  // 16 colours, one row
        0, 0, 31, 0, 0, 124,  // Transparent, red, blue
    ])
    tim.append(Data(count: 13 * 2))
    tim.append(contentsOf: [
        14, 0, 0, 0, 0, 0, 0, 0,  // Image length and origin
        1, 0, 1, 0, 0x21, 0,  // One word, one row, four indices
    ])
    let atlas = try Atlas(tim)
    #expect(atlas.unpacked() == [255, 0, 0, 255, 0, 0, 255, 255, 0, 0, 0, 0, 0, 0, 0, 0])
    #expect(try atlas.uv(0, 0, 0) == SIMD2<Float>(0.125, 0.5))
    #expect(throws: FormatError.self) { try Atlas(tim.dropLast()) }
}

/// Five palettes make three columns and two rows. The sixth tile stays transparent.
@Test func everyPaletteGetsItsOwnTile() throws {
    let palettes = 5, width = 8, height = 2
    let indices: [UInt8] = [0x10, 0x32, 0x54, 0x76, 0x98, 0xba, 0xdc, 0xfe]
    /// Distinct colors, all opaque.
    func color(_ palette: Int, _ index: Int) -> Int { 1 + palette * 1000 + index * 37 }

    var tim = Data([16, 0, 0, 0, 8, 0, 0, 0, UInt8(12 + palettes * 32), 0, 0, 0, 0, 0, 0, 0])
    tim.append(contentsOf: [16, 0, UInt8(palettes), 0])
    for palette in 0..<palettes {
        for index in 0..<16 {
            let value = color(palette, index)
            tim.append(contentsOf: [UInt8(value & 255), UInt8(value >> 8)])
        }
    }
    tim.append(contentsOf: [UInt8(12 + indices.count), 0, 0, 0, 0, 0, 0, 0, UInt8(width / 4), 0, UInt8(height), 0])
    tim.append(contentsOf: indices)
    let atlas = try Atlas(tim)

    #expect(atlas.columns == 3 && atlas.atlasWidth == 24 && atlas.atlasHeight == 4)
    let pixels = atlas.unpacked()
    for y in 0..<atlas.atlasHeight {
        for x in 0..<atlas.atlasWidth {
            let palette = y / height * atlas.columns + x / width
            // The texels count 0, 1, 2... along the rows of a tile.
            let value = palette < palettes ? color(palette, y % height * width + x % width) : 0
            let channels = [0, 5, 10].map { UInt8(((value >> $0) & 31) * 255 / 31) }
            let texel = (y * atlas.atlasWidth + x) * 4
            #expect(Array(pixels[texel..<texel + 4]) == channels + [value == 0 ? 0 : 255], "\(x), \(y)")
            let color = atlas.color(at: [x, y])
            #expect([color.x, color.y, color.z, color.w] == channels + [value == 0 ? 0 : 255], "\(x), \(y)")
        }
    }
}

@Test func parentOrderingAndCycleDetection() throws {
    func skeleton(rootParent: Int8) -> Data {
        MotionFixture(
            joints: [
                .init(parent: 1, rotation: 0, bindX: 3),
                .init(parent: rootParent, translation: 0),
            ],
            frames: [.init(y: 4, rotations: [.quarterTurn(negativeSine: -128)])],
            scaleShift: 1
        ).encode()
    }
    let pose = try Motion(skeleton(rootParent: -1)).pose(PoseSample(frame: 0))
    #expect(pose[0].offset == SIMD3<Float>(6, 8, 0))
    #expect(pose[0].point(SIMD3(0, 1, 0)) == SIMD3<Float>(5, 8, 0))
    #expect(throws: FormatError.self) { try Motion(skeleton(rootParent: 0)) }
}

@Test func localImageSelection() {
    let raw = URL(fileURLWithPath: "/LocalDiscs/Game.bin")
    let compressed = raw.appendingPathExtension("ecm")
    let other = URL(fileURLWithPath: "/LocalDiscs/Other.BIN")
    let cue = raw.deletingPathExtension().appendingPathExtension("cue")
    #expect(Library.localImage(in: [cue], last: nil) == nil)
    #expect(Library.localImage(in: [compressed], last: nil) == compressed)
    #expect(Library.localImage(in: [compressed, raw, cue], last: nil) == raw)
    #expect(Library.localImage(in: [raw, compressed], last: compressed) == compressed)
    #expect(Library.localImage(in: [raw, compressed, other], last: nil) == nil)
    #expect(Library.localImage(in: [other, raw], last: raw) == raw)
}
