import Foundation
import SH1Assets
import SH1TestSupport
import Testing
@testable import Mods
@testable import SH1Rendering

/// The folder that holds a finished pack, from `SHR_PACKS`. Without it these tests are skipped.
private let packs = ProcessInfo.processInfo.environment["SHR_PACKS"].map { URL(filePath: $0) }

/// Every row of the indexes has its picture, and every picture can be read. Run it before a pack goes out.
@Suite(.enabled(if: packs != nil, "SHR_PACKS is not set"))
struct InstalledPackTests {
    private struct Sheet: Decodable {
        let page: String
        let layers: [PageSheet.Layer]
        let detailOnly: [Int]?
    }

    private func folder(_ path: KeyPath<PictureFolders, URL?>) throws -> URL {
        let directory = try #require(packs)
        let pack = try #require(TexturePack.find(in: directory).pack)
        return try #require(pack.pictures[keyPath: path])
    }

    @Test func pagesAreComplete() throws {
        let streets = try folder(\.streets)
        var rows = [Sheet]()
        for name in ["index.json", "town.json"] {
            let data = try Data(contentsOf: streets.appending(path: "Atlases").appending(path: name))
            rows += try JSONDecoder().decode([Sheet].self, from: data)
        }
        let surfaces = PageSheet.surfaces(in: streets, pages: Set(rows.map(\.page)), isTown: true)
        #expect(surfaces.count == rows.reduce(0) { $0 + $1.layers.count + ($1.detailOnly?.count ?? 0) })
        #expect(surfaces.allSatisfy { $0.picture.reference != nil && $0.mask.reference != nil })
        #expect(PageSheet.treeCrown(in: streets) != nil)
    }

    @Test func roomIsComplete() throws {
        let rooms = try folder(\.rooms)
        let pictures = CafePicture.surfaces(in: rooms)
        var rows = 0
        for name in ["Interior", "CafeProps"] {
            let data = try Data(contentsOf: rooms.appending(path: name).appending(path: "index.json"))
            rows += try JSONDecoder().decode([CafePicture].self, from: data).count
        }
        #expect(pictures.count == rows)
        let others = (CafePrint.all + [.poster]).compactMap { $0.surface(in: rooms) }
        #expect(others.count == CafePrint.all.count + 1 && CafePanelling.surface(in: rooms) != nil)
        #expect(!CafeDetailSheet.surfaces(in: rooms).isEmpty && !CafePatterns(directory: rooms).surfaces.isEmpty)
        #expect((pictures + others).allSatisfy { $0.layer.reference != nil })
    }

    @Test(.needsDisc, arguments: [Location.opening, .town]) func roadHasEveryLook(location: Location) throws {
        let map = try TestDisc.map(location, loadStory: false)
        let surfaces = HDTextures().surfaces(of: map, pictures: try folder(\.streets))
        #expect(Set(surfaces.map(\.name)).isSuperset(of: ["Asphalt", "Curb", "Sidewalk"]))
    }

    /// A repair names its sheet, so a sheet with a new name would lose it without a word.
    @Test(.needsDisc) func townHasEveryRepair() throws {
        let map = try TestDisc.map(.town, loadStory: false)
        let surfaces = HDTextures().surfaces(of: map, pictures: try folder(\.streets))
        let repairs = Set(surfaces.compactMap { ($0 as? PageSurface)?.repair.rawValue })
        #expect(repairs.isSuperset(of: PageRepair.doorPanel.rawValue...PageRepair.counter.rawValue))
    }
}
