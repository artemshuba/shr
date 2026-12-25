import Foundation

/// BODYPROG.BIN of SLES-01514, the program that all maps share, with the tables in it.
package struct GameProgram: Sendable {
    /// Where the console loads it.
    package static let base = 0x8002_5690

    /// As it is in the memory of the console.
    package let data: Data

    /// - Parameter file: BODYPROG.BIN as it is on the disc.
    init(_ file: Data) {
        data = Self.decode(file)
    }

    /// The place of an address in ``data``. It can be outside.
    func offset(of address: Int) -> Int { address - Self.base }

    /// `Fs_DecryptOverlay`. Every word is masked with the next state of a generator.
    private static func decode(_ file: Data) -> Data {
        let words = file.count / 4
        let bytes = [UInt8](unsafeUninitializedCapacity: words * 4) { target, count in
            count = words * 4
            file.withUnsafeBytes { source in
                var mask: UInt32 = 0, word = 0
                while word < words {
                    mask = (mask &+ 0x0130_9125) &* 0x03a4_52f7
                    let value = UInt32(littleEndian: source.loadUnaligned(fromByteOffset: 4 * word, as: UInt32.self))
                    UnsafeMutableRawBufferPointer(target)
                        .storeBytes(of: (value ^ mask).littleEndian, toByteOffset: 4 * word, as: UInt32.self)
                    word += 1
                }
            }
        }
        return Data(bytes)
    }
}

/// Tables that the rows of a map refer to.
extension GameProgram {
    static let soundPairCount = 25
    private static let soundPairs = 0x8002_5dec, soundPairSize = 4
    private static let itemTurns = 0x8002_6fcc, itemTurnSize = 4
    private static let paperMapFiles = 0x800a_95bc, paperMapCount = 24
    /// The jump table of GameFs_UniqueItemModelLoad.
    private static let itemModels = 0x8002_76f8
    /// A case of it begins with `addiu a0, zero, file` among this many words.
    private static let caseLength = 3, loadsFile = 0x2404
    /// Items before this number are nothing that Harry can hold.
    private static let firstItem = 32, itemCount = 224
    /// A turn has 4096 units.
    private static let turnUnit = Float.pi / 2048

    /// SFX_PAIRS: what a door sounds like as Harry leaves and once he is there. Zero is silence.
    func doorSounds(_ pair: Int) throws -> (opens: Int, closes: Int) {
        guard (0..<Self.soundPairCount).contains(pair) else { throw FormatError("Unknown sound of a door.") }

        let row = offset(of: Self.soundPairs) + pair * Self.soundPairSize
        try data.check(row, Self.soundPairSize)
        return (data.u16(row), data.u16(row + 2))
    }

    /// INV_ITEM_ROTATIONS: how a thing leans in front of the camera, around the X and Z axes in radians.
    func tilt(ofItem item: Int) throws -> SIMD2<Float> {
        guard (0..<Self.itemCount).contains(item - Self.firstItem) else { throw FormatError("Unknown item \(item).") }

        let row = offset(of: Self.itemTurns) + (item - Self.firstItem) * Self.itemTurnSize
        try data.check(row, Self.itemTurnSize)
        return SIMD2(Float(data.i16(row)), Float(data.i16(row + 2))) * Self.turnUnit
    }

    /// The number of the file with the model of a thing.
    func modelFile(ofItem item: Int) throws -> Int {
        guard (0..<Self.itemCount).contains(item - Self.firstItem) else { throw FormatError("Unknown item \(item).") }

        let row = offset(of: Self.itemModels) + (item - Self.firstItem) * 4
        try data.check(row, 4)
        let start = offset(of: data.u32(row))
        try data.check(start, Self.caseLength * 4)
        let words = (0..<Self.caseLength).map { data.u32(start + $0 * 4) }
        guard let word = words.first(where: { $0 >> 16 == Self.loadsFile }) else {
            throw FormatError("Unknown model of item \(item).")
        }

        return word & 0xffff
    }

    /// `g_PaperMapFileIdxs`: how far the picture of a paper map is behind the first one among the files.
    func paperMapFile(_ map: Int) throws -> Int {
        guard (0..<Self.paperMapCount).contains(map) else { throw FormatError("Unknown paper map \(map).") }

        let place = offset(of: Self.paperMapFiles) + map
        try data.check(place, 1)
        return data.u8(place)
    }
}
