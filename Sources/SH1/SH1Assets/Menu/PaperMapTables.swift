import Foundation

/// What the paper maps are made of besides their pictures: the tables of `paper_map.c`, by `e_PaperMapIdx`.
package struct PaperMapTables: Sendable {
    /// A mark that Harry makes on a map once its flag is set.
    package struct Mark: Sendable, Equatable {
        package let flag: Int
        /// The upper left corner on the picture of the map, from its center. A pixel is half a line high.
        package let place: SIMD2<Int>
        /// The part of the picture with the marks.
        package let origin, size: SIMD2<Int>
    }

    /// Where a sector of a building lies on its map: a point for every sector along Z and then along X.
    package struct Building: Sendable {
        private let points: [SIMD2<Int>]
        private let rows: Int
        /// The first sector in the table.
        private let first: SIMD2<Int>

        fileprivate init(_ data: Data, at offset: Int, columns: Int, rows: Int, first: SIMD2<Int>) throws {
            try data.check(offset, columns * rows * 2)
            points = (0..<columns * rows).map { SIMD2(data.i8(offset + $0 * 2), data.i8(offset + $0 * 2 + 1)) }
            self.rows = rows
            self.first = first
        }

        /// The center of a sector. Nil outside of the building.
        package func center(of sector: SIMD2<Int>) -> SIMD2<Int>? {
            let column = sector.x - first.x, row = sector.y - first.y
            guard column >= 0, (0..<rows).contains(row), points.indices.contains(column * rows + row) else {
                return nil
            }

            return points[column * rows + row]
        }
    }

    package static let count = 24

    private static let links = 0x800a_dd38, linkSize = 2
    private static let schoolPoints = 0x800a_dd6c, hospitalPoints = 0x800a_dddc, otherHospitalPoints = 0x800a_de18
    private static let markSets = 0x800a_e3b4, markSetSize = 12, markSize = 4
    /// The file with the marks of a map, `g_PaperMapMarkingFileIdxs`. The last value stands for none.
    private static let markFiles = 0x800a_95d4, noFile = 0xff

    package let school, hospital, otherHospital: Building
    /// The maps of the floors above and below. Zero for none.
    private let floors: [(up: Int, down: Int)]
    private let marks: [[Mark]]
    private let files: [Int?]

    init(_ program: GameProgram) throws {
        let data = program.data
        func table(_ address: Int, _ size: Int) throws -> Int {
            let offset = program.offset(of: address)
            try data.check(offset, size)
            return offset
        }

        school = try Building(
            data, at: program.offset(of: Self.schoolPoints), columns: 8, rows: 7, first: [-4, -2])
        hospital = try Building(
            data, at: program.offset(of: Self.hospitalPoints), columns: 5, rows: 6, first: [-1, -2])
        otherHospital = try Building(
            data, at: program.offset(of: Self.otherHospitalPoints), columns: 8, rows: 8, first: [-4, -4])

        let links = try table(Self.links, Self.count * Self.linkSize)
        floors = (0..<Self.count).map { (data.u8(links + $0 * 2), data.u8(links + $0 * 2 + 1)) }
        let files = try table(Self.markFiles, Self.count)
        self.files = (0..<Self.count).map {
            let file = data.u8(files + $0)
            return file == Self.noFile ? nil : file
        }

        let sets = try table(Self.markSets, Self.count * Self.markSetSize)
        marks = try (0..<Self.count).map { map in
            let set = sets + map * Self.markSetSize
            guard data.u32(set) != 0 else { return [] }

            return try Self.marks(
                of: data, cells: program.offset(of: data.u32(set)), places: program.offset(of: data.u32(set + 4)),
                flags: data.u16(set + 8)..<data.u16(set + 10))
        }
    }

    package func above(_ map: Int) -> Int? { floors[map].up == 0 ? nil : floors[map].up }

    package func below(_ map: Int) -> Int? { floors[map].down == 0 ? nil : floors[map].down }

    /// Everything that Harry can write on a map.
    package func marks(on map: Int) -> [Mark] { marks.indices.contains(map) ? marks[map] : [] }

    /// How far the picture with the marks of a map is behind the first one among the files.
    func markFile(of map: Int) -> Int? { files.indices.contains(map) ? files[map] : nil }

    /// func_80068E0C. Each place has two flags with a picture of their own.
    private static func marks(of data: Data, cells: Int, places: Int, flags: Range<Int>) throws -> [Mark] {
        let count = flags.count / 2
        try data.check(places, count * markSize)
        return try (0..<count * 2).compactMap { index in
            let place = places + index / 2 * markSize, cell = data.u8(place + 2 + index % 2)
            guard cell != 0 else { return nil }

            let box = cells + cell * markSize
            try data.check(box, markSize)
            return Mark(
                flag: flags.lowerBound + index + 1, place: [data.i8(place) * 2, data.i8(place + 1) * 2],
                origin: [data.u8(box), data.u8(box + 1)], size: [data.u8(box + 2), data.u8(box + 3)])
        }
    }
}
