import Foundation

/// A part of the world that several maps share, a row of MAP_INFOS.
package struct MapArea: Sendable {
    /// `s_MapInfo`
    private enum Row {
        static let file = 0, tag = 2, flags = 6, size = 16
        static let tagLength = 4
        /// What the file number says when there is none.
        static let noFile = -1
    }

    /// MapFlag_OneActiveChunk and MapFlag_TwoActiveChunks.
    private static let fewSectors = 3
    /// MapFlag_Interior.
    private static let interior = 4
    /// The header points to the row.
    private static let header = 4
    /// A sector is this wide, in metres.
    package static let sectorSize: Float = 40

    /// What the names of its sectors begin with.
    package let tag: String
    /// The number of the file with the models that all of its sectors share.
    let sharedModels: Int?
    /// Whether the area consists of rooms. The game shows only the sector that the camera is in then, and picks darker
    /// light and closer fog.
    package let isInterior: Bool
    package var runZones = RunZones.normal
    /// Where the flashlight shines on water.
    private(set) var waterZones = [WaterZone]()
    /// Vc_IsInSelfViewRestrictedZone. A piece of the ground of either town, on the axes of the renderer, where the
    /// camera may not look through Harry's eyes.
    package var noSelfView: (low: SIMD2<Float>, high: SIMD2<Float>)? {
        switch tag {
        case "THR": ([201.8, 68], [230, 92])
        case "SPR": ([-230, -12], [-201, 12])
        default: nil
        }
    }

    init(tag: String, sharedModels: Int?, isInterior: Bool) {
        self.tag = tag
        self.sharedModels = sharedModels
        self.isInterior = isInterior
    }
}

extension MapArea {
    init(overlay: Data, program: GameProgram) throws {
        try overlay.check(Self.header, 4)
        let row = program.offset(of: overlay.u32(Self.header))
        try program.data.check(row, Row.size)

        let data = program.data, name = row + Row.tag
        let letters = data[name..<name + Row.tagLength].prefix { $0 != 0 }
        let flags = data.u8(row + Row.flags), file = data.i16(row + Row.file)
        guard !letters.isEmpty, let tag = String(data: letters, encoding: .ascii) else {
            throw FormatError("Unknown area of a map.")
        }

        self.init(
            tag: tag, sharedModels: file == Row.noFile ? nil : file,
            isInterior: flags & Self.interior != 0 && flags & Self.fewSectors != 0)
        runZones = try RunZones(row: row, in: program)
        waterZones = try WaterZone.all(row: row, in: program)
    }

    /// The place of a sector, from the name of its file: THR00FF is the one at 0 and -1. Nil for a file of another
    /// area.
    func sector(named name: String) -> SIMD2<Int>? {
        let digits = name.dropFirst(tag.count)
        guard name.hasPrefix(tag), digits.count == 4,
            let x = UInt8(digits.prefix(2), radix: 16), let z = UInt8(digits.suffix(2), radix: 16)
        else { return nil }

        return SIMD2(Int(Int8(bitPattern: x)), Int(Int8(bitPattern: z)))
    }

    /// The sector around a point, in metres on the axes of the renderer.
    package static func sector(at point: SIMD2<Float>) -> SIMD2<Int> {
        SIMD2(Int((point.x / sectorSize).rounded(.down)), Int((-point.y / sectorSize).rounded(.down)))
    }
}
