import SHCore
import Foundation
import Testing
@testable import SH1Assets

@Test func rejectsTruncatedImages() {
    for data in [Data(), Data([69, 67, 77, 0, 60])] {
        #expect(throws: FormatError.self) { try Sectors(data) }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func localImage() throws {
    guard let path = ProcessInfo.processInfo.environment["SH_DISC"] else { return }
    let library = try Library(url: URL(fileURLWithPath: path))
    #expect(library.fileCount == 2310)
    #expect(library.names.count == 48)
    var frames = 0
    for name in library.names {
        do {
            let model = try library.model(name)
            for frame in 0..<model.frameCount {
                let pose = model.positions(frame: frame)
                if pose.count != model.uvs.count || pose.contains(where: {
                    !$0.x.isFinite || !$0.y.isFinite || !$0.z.isFinite
                }) {
                    Issue.record("Invalid pose for \(name) at frame \(frame)")
                    break
                }
                if frame + 1 < model.frameCount {
                    let mid = model.positions(sample: PoseSample(frame: frame, next: frame+1, fraction: 0.5))
                    if mid.count != pose.count || mid.contains(where: {
                        !$0.x.isFinite || !$0.y.isFinite || !$0.z.isFinite
                    }) {
                        Issue.record("Invalid interpolated pose for \(name) at frame \(frame)")
                        break
                    }
                }
                frames += 1
            }
            let first = model.positions(frame: 0)
            #expect(first.count == model.uvs.count)
            #expect(first.count > 0)
            #expect(model.atlas.rgba.count == model.atlas.atlasWidth * model.atlas.atlasHeight * 4)
            if name == "HERO" {
                #expect(model.triangles == 608)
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
    var tim = Data(repeating: 0, count: 66)
    tim[0] = 16
    tim[4] = 8
    tim[8] = 44
    tim[16] = 16
    tim[18] = 1
    tim[22] = 31
    tim[25] = 124
    tim[52] = 14
    tim[60] = 1
    tim[62] = 1
    tim[64] = 0x21
    let atlas = try Atlas(tim)
    #expect(atlas.rgba == [255,0,0,255, 0,0,255,255, 0,0,0,0, 0,0,0,0])
    #expect(try atlas.uv(0,0,0) == SIMD2<Float>(0.125,0.5))
    #expect(throws: FormatError.self) { try Atlas(tim.dropLast()) }
}

@Test func parentOrderingAndCycleDetection() throws {
    var bytes = Data(repeating: 0, count: 44)
    bytes[0] = 32
    bytes[2] = 1
    bytes[3] = 1
    bytes[4] = 12
    bytes[6] = 2
    bytes[12] = 44
    bytes[16] = 1
    bytes[18] = 1
    bytes[20] = 1
    bytes[22] = 255
    bytes[23] = 3
    bytes[26] = 255
    bytes[27] = 255
    bytes[33] = 4
    bytes[36] = 128
    bytes[38] = 127
    bytes[43] = 127
    let pose = try Motion(bytes).pose(PoseSample(frame: 0))
    #expect(pose[0].offset == SIMD3<Float>(6,8,0))
    #expect(pose[0].point(SIMD3(0,1,0)) == SIMD3<Float>(5,8,0))
    bytes[26] = 0
    #expect(throws: FormatError.self) { try Motion(bytes) }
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
