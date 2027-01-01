import CoreImage
import Foundation
import SH1Assets
import SH1Rendering
import Testing
import simd
@testable import Mods

/// A sheet of one row with a protected rectangle at each end and a texel that two palettes share.
private func sheet(feather: Int?) -> PageSheet {
    PageSheet(
        name: "Test", page: "Page", file: "Page.png", width: 8, height: 1, overlap: [5],
        protect: [[0, 0, 2, 1], [7, 0, 8, 1]], feather: feather, layers: [], detailOnly: nil)
}

/// The rows of an index with one page, in the folder of the player's pictures.
private func folder(palettes: [Int], pictureSide: Int = 64) throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let sheets = directory.appending(path: "Atlases")
    try FileManager.default.createDirectory(at: sheets, withIntermediateDirectories: true)
    let layers = palettes.map { ["palette": $0, "gain": [1, 1, 1]] as [String: Any] }
    let row: [String: Any] = [
        "name": "Yard", "page": "PAGE", "file": "PAGE.png", "width": 16, "height": 16, "overlap": [Int](),
        "protect": [[Int]](), "layers": layers, "detailOnly": [5],
    ]
    try JSONSerialization.data(withJSONObject: [row]).write(to: sheets.appending(path: "index.json"))
    let picture = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: pictureSide, height: 64))
    try CIContext().writePNGRepresentation(
        of: picture, to: sheets.appending(path: "PAGE.png"), format: .RGBA8,
        colorSpace: CGColorSpaceCreateDeviceRGB())
    return directory
}

/// What is protected stays as on the disc, and the picture fades in around it.
@Test func pageMaskFadesAroundProtectedTexels() throws {
    func shares(_ feather: Int?) -> [UInt8]? {
        sheet(feather: feather).mask.map { mask in stride(from: 0, to: mask.bytes.count, by: 4).map { mask.bytes[$0] } }
    }

    #expect(shares(nil) == [0, 0, 255, 255, 255, 0, 255, 0])
    #expect(shares(2) == [0, 0, 66, 189, 255, 0, 66, 0])
    #expect(shares(-1) == nil)
}

/// Only the pages of the map count, and only a picture with the shape of its page.
@Test func pagesNeedTheirPicture() throws {
    let good = try folder(palettes: [2, 3, 99]), wide = try folder(palettes: [2], pictureSide: 128)
    defer { for directory in [good, wide] { try? FileManager.default.removeItem(at: directory) } }

    let surfaces = PageSheet.surfaces(in: good, pages: ["PAGE"], isTown: false)
    #expect(surfaces.map(\.palette) == [2, 3, 5] && surfaces.allSatisfy { $0.name == "Yard" })
    let picture = try #require(surfaces.first?.picture.reference?.textureAsset)
    #expect(picture.width == 64 && Array(picture.bytes.prefix(4)) == [255, 0, 0, 255])
    #expect(PageSheet.surfaces(in: good, pages: ["OTHER"], isTown: false).isEmpty)
    #expect(PageSheet.surfaces(in: wide, pages: ["PAGE"], isTown: false).isEmpty)
}

/// The slabs of a cell stay inside it, also those that go a texel beyond.
@Test func slabsStayInTheirCell() {
    let paving = PavingGrid(
        grid: [2, 2], firstRow: 1, origins: [[32, 0], [64, 0]], heightMeters: [0, 0.26], panels: nil)
    #expect(paving.isValid)
    #expect(paving.cell(at: [32, 0, 64, 31]) == 0 && paving.cell(at: [64, 0, 95, 31]) == 1)
    #expect(paving.cell(at: [0, 0, 31, 31]) == nil)
    #expect(paving.place(of: [32.5, 0.5], in: 0) == [0.001, 1.001])
    #expect(simd_distance(paving.place(of: [95.5, 31.5], in: 1), [1.999, 1.999]) < 1e-5)
}

/// The shader knows where the door and the porch stand in the old town, so other maps keep the plain sheet.
@Test func townRepairsStayInTheTown() {
    for (file, palette, repair) in [
        ("THR1601F-v1.png", 0, PageRepair.doorPanel), ("THR0002F-v1.png", 2, .siding),
        ("THR4001F-v1.png", 0, .stucco), ("THR3301F-v3.png", 7, .shopWall),
        ("THR4101F-next-v2.png", 3, .townPlaster), ("THR0004F-v1.png", 1, .shutter), ("THR0002F-v1.png", 1, .timber),
        ("THR1401F-next-v2.png", 9, .decal), ("THR3501H-next-v2.png", 2, .hubcap),
        ("THR6401F-west-v1.png", 1, .parapet), ("THR6402H-cross-v2.png", 8, .patrolDoor),
    ] {
        #expect(PageRepair(file: file, palette: palette, isTown: true) == repair)
        #expect(PageRepair(file: file, palette: palette, isTown: false) == .none)
        #expect(!repair.cutsHoles && repair.donor == nil)
    }
}
