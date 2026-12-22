import Foundation

struct FormatError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension Data {
    func check(_ offset: Int, _ length: Int) throws {
        guard offset >= 0, length >= 0, offset <= count, length <= count - offset else {
            throw FormatError("Incomplete or invalid data at byte \(offset).")
        }
    }

    // These reads follow a range check for the containing record.
    func u8(_ i: Int) -> Int { Int(self[i]) }
    func i8(_ i: Int) -> Int { Int(Int8(bitPattern: self[i])) }
    func u16(_ i: Int) -> Int { u8(i) | u8(i+1) << 8 }
    func i16(_ i: Int) -> Int { Int(Int16(bitPattern: UInt16(u16(i)))) }
    func u32(_ i: Int) -> Int { u16(i) | u16(i+2) << 16 }
}

// This PAL pressing stores each Mode 2 sector as a literal 16-byte header
// followed by one ECM record. Skip parity and XA audio, retaining file data only.
struct Sectors {
    let bytes: Data
    private var offsets: [Int] = []

    init(_ image: Data) throws {
        bytes = image
        let count = 0xb847 // Start of HILL, the XA archive.
        if image.starts(with: [69, 67, 77, 0]) {
            var p = 4
            for _ in 0..<count {
                try image.check(p, 18)
                guard image[p] == 60, image[p+17] == 2 || image[p+17] == 3 else {
                    throw FormatError("Unsupported ECM layout. Open an uncompressed PAL BIN instead.")
                }
                offsets.append(p+22)
                p += 18 + (image[p+17] == 2 ? 2052 : 2328)
            }
            try image.check(p, 0)
        } else {
            try image.check(0, count * 2352)
            offsets = (0..<count).map { $0 * 2352 + 24 }
        }
    }

    func read(_ lba: Int, _ size: Int) throws -> Data {
        guard lba >= 0, size > 0, lba < offsets.count, size <= (offsets.count-lba)*2048 else {
            throw FormatError("File lies outside the data track.")
        }
        var result = Data(capacity: size)
        while result.count < size {
            let start = offsets[lba + result.count/2048]
            result.append(bytes[start..<(start + min(2048, size-result.count))])
        }
        return result
    }
}

public struct Library: Sendable {
    struct Entry: Sendable {
        let lba, size: Int
    }
    private let sectors: Sectors
    private let entries: [String: Entry]
    public let names: [String]
    public var fileCount: Int { entries.count }

    public init(url: URL) throws {
        let disc = try Sectors(Data(contentsOf: url, options: .mappedIfSafe))
        guard try disc.read(23, 64).range(of: Data("SLES_015.14".utf8)) != nil else {
            throw FormatError("Expected Silent Hill for PlayStation, European release SLES-01514.")
        }
        let exe = try disc.read(24, 83968)
        guard exe.starts(with: "PS-X EXE".utf8) else { throw FormatError("Missing PS-X executable.") }
        let folders = "1ST ANIM BG CHARA ITEM MISC SND TEST TIM VIN VIN2 VIN3 VIN4 VIN5 XA".components(separatedBy: " ")
        let types = "TIM VAB BIN DMS ANM PLM IPD ILM TMD DAT KDT CMP TXT UU1 UU2 XA".components(separatedBy: " ")
        var table = [String: Entry]()
        for index in 0..<2310 {
            let p = 0xb8fc + 12 * index
            let meta = exe.u32(p), a = exe.u32(p+4), b = exe.u32(p+8)
            let dir = a & 15
            guard dir < folders.count else { throw FormatError("Invalid file directory.") }
            let packed = ((a >> 4) & 0xffffff) | ((b & 0xffffff) << 24)
            let chars = (0..<8).map { UInt8(32 + ((packed >> (6 * $0)) & 63)) }
            let name = String(decoding: chars, as: UTF8.self).trimmingCharacters(in: .whitespaces)
            let key = folders[dir] + "/" + name + "." + types[(b >> 24) & 15]
            table[key] = Entry(lba: meta & 0x7ffff, size: (meta >> 19) * 256)
        }
        guard table["CHARA/HERO.ILM"] != nil else { throw FormatError("Missing character directory.") }
        entries = table
        sectors = disc
        let models = table.keys.filter { $0.hasPrefix("CHARA/") && $0.hasSuffix(".ILM") }
            .map { String($0.dropFirst(6).dropLast(4)) }
            .filter { $0 != "DUMMY" && $0 != "HERO" }.sorted()
        names = ["HERO"] + models
    }

    func file(_ path: String) throws -> Data {
        guard let entry = entries[path] else { throw FormatError("Missing \(path).") }
        return try sectors.read(entry.lba, entry.size)
    }

    public func model(_ name: String) throws -> CharacterModel {
        guard names.contains(name) else { throw FormatError("Unknown character.") }
        let textures = ["WRM":"CHARA/WORM", "BIRD":"CHARA/REBIRD", "MTH":"CHARA/MOTH",
                        "MAN":"TEST/DEV", "EI":"TEST/EI"]
        let animations = ["HERO":"HB_BASE", "BD2":"BIRD", "BLISA":"BLS", "BOS2":"BOS",
                          "CLD3":"CLD2", "CLD4":"CLD2", "DARIA":"DA", "DG2":"DOG",
                          "LISA":"LS", "PRSD":"PRS", "SIBYL":"SBL", "TDRA":"TDA"]
        let texture = (textures[name] ?? "CHARA/" + name) + ".TIM"
        let animation = "ANIM/" + (animations[name] ?? name) + ".ANM"
        return try CharacterModel(name: name, geometry: file("CHARA/\(name).ILM"),
                                  texture: file(texture), motion: file(animation),
                                  texturePath: texture, motionPath: animation)
    }
}
