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
    func u16(_ i: Int) -> Int { u8(i) | u8(i + 1) << 8 }
    func i16(_ i: Int) -> Int { Int(Int16(bitPattern: UInt16(u16(i)))) }
    func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
    func i32(_ i: Int) -> Int { Int(Int32(bitPattern: UInt32(u32(i)))) }
}

// This PAL pressing stores each Mode 2 sector as a literal 16-byte header
// followed by one ECM record. Keep the data track indexed separately from XA streams.
struct Sectors {
    let bytes: Data
    private var offsets: [Int] = []
    private var xaStart: Int?

    init(_ image: Data) throws {
        bytes = image
        let count = 0xb847  // Start of HILL, the XA archive.
        if image.starts(with: [69, 67, 77, 0]) {
            var p = 4
            for _ in 0..<count {
                try image.check(p, 18)
                guard image[p] == 60, image[p + 17] == 2 || image[p + 17] == 3 else {
                    throw FormatError("Unsupported ECM layout. Open an uncompressed PAL BIN instead.")
                }
                offsets.append(p + 22)
                p += 18 + (image[p + 17] == 2 ? 2052 : 2328)
            }
            try image.check(p, 0)
            xaStart = p
        } else {
            try image.check(0, count * 2352)
            offsets = (0..<count).map { $0 * 2352 + 24 }
        }
    }

    /// Return the XA file/channel/submode/coding header and 2304 payload bytes.
    /// The ECM stream stores only one copy of the four-byte subheader.
    func xaReader(through last: Int) throws -> (Int) throws -> Data {
        let start = offsets.count
        guard last >= start, last < 270000 else { throw FormatError("Invalid XA bounds.") }
        var records = [Int]()
        if var p = xaStart {
            for _ in start...last {
                try bytes.check(p, 18)
                guard bytes[p] == 60, bytes[p + 17] == 2 || bytes[p + 17] == 3 else {
                    throw FormatError("Unsupported ECM XA layout. Open an uncompressed PAL BIN instead.")
                }
                records.append(bytes[p + 17] == 3 ? p + 18 : -1)
                p += 18 + (bytes[p + 17] == 2 ? 2052 : 2328)
            }
        }
        return { lba in
            guard (start...last).contains(lba) else { throw FormatError("XA sector out of range.") }
            let p = records.isEmpty ? lba * 2352 + 20 : records[lba - start]
            if p < 0 { return Data(repeating: 0, count: 2308) }
            try bytes.check(p, 2308)
            return Data(bytes[p..<p + 2308])
        }
    }

    func read(_ lba: Int, _ size: Int) throws -> Data {
        guard lba >= 0, size > 0, lba < offsets.count, size <= (offsets.count - lba) * 2048 else {
            throw FormatError("File lies outside the data track.")
        }
        var result = Data(capacity: size)
        while result.count < size {
            let start = offsets[lba + result.count / 2048]
            result.append(bytes[start..<(start + min(2048, size - result.count))])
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
    /// The files in the order of the game's own table, which numbers them.
    private let order: [String]
    /// The program of the console with its header, SLES_015.14.
    let executable: Data
    /// What all maps share, read once.
    let program: GameProgram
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
        var table = [String: Entry](), order = [String]()
        for index in 0..<2310 {
            let p = 0xb8fc + 12 * index
            let meta = exe.u32(p), a = exe.u32(p + 4), b = exe.u32(p + 8)
            let dir = a & 15
            guard dir < folders.count else { throw FormatError("Invalid file directory.") }
            let packed = ((a >> 4) & 0xffffff) | ((b & 0xffffff) << 24)
            let chars = (0..<8).map { UInt8(32 + ((packed >> (6 * $0)) & 63)) }
            let name = String(decoding: chars, as: UTF8.self).trimmingCharacters(in: .whitespaces)
            let key = folders[dir] + "/" + name + "." + types[(b >> 24) & 15]
            table[key] = Entry(lba: meta & 0x7ffff, size: (meta >> 19) * 256)
            order.append(key)
        }
        guard table["CHARA/HERO.ILM"] != nil else { throw FormatError("Missing character directory.") }
        entries = table
        self.order = order
        sectors = disc
        executable = exe
        guard let main = table["1ST/BODYPROG.BIN"] else { throw FormatError("Missing the main program.") }

        program = GameProgram(try disc.read(main.lba, main.size))
        let models = table.keys.filter { $0.hasPrefix("CHARA/") && $0.hasSuffix(".ILM") }
            .map { String($0.dropFirst(6).dropLast(4)) }
            .filter { $0 != "DUMMY" && $0 != "HERO" }.sorted()
        names = ["HERO"] + models
    }

    /// The movie of a map and the voices that its commands play.
    ///
    /// - Parameter missing: How many pictures at the end stay away.
    func storyMedia(movie path: String, commands: [Int], leavingOut missing: Int = 0) throws -> StoryMedia {
        guard let movie = entries[path] else { throw FormatError("Missing \(path).") }

        // The size counts ten sectors as one block of 256 bytes.
        let frames = movie.size / 256 - missing
        return try StoryMedia(
            movie: (movie.lba, frames), voices: commands.map(voice), commands: commands,
            read: sectors.xaReader(through: movie.lba + frames * 10 - 1))
    }

    /// `g_FileXaLoc` in the executable: the first sectors of the streams with voices.
    private static let voiceStreams = 0x125b4
    /// The names of the streams, such as `XA/05_02152.XA`, end with their length in sectors.
    private static let streamLengthDigits = 5

    /// A voice that SD_Call plays, as a WAVE file.
    func voice(command: Int) throws -> Data {
        let clip = try VoiceClip(command: command, in: program)
        let start = executable.u32(Self.voiceStreams + 4 * clip.stream)
        guard let path = entries.first(where: { $0.key.hasPrefix("XA/") && $0.value.lba == start })?.key,
            let length = Int(path.dropLast(".XA".count).suffix(Self.streamLengthDigits))
        else { throw FormatError("Missing the voice \(command).") }

        return try clip.wave(from: start, length: length, read: sectors.xaReader(through: start + length - 1))
    }

    func file(_ path: String) throws -> Data {
        guard let entry = entries[path] else { throw FormatError("Missing \(path).") }
        return try sectors.read(entry.lba, entry.size)
    }

    /// The path of a file, by its number in the game's own table.
    func path(ofFile number: Int) throws -> String {
        guard order.indices.contains(number) else { throw FormatError("Unknown file \(number).") }

        return order[number]
    }

    /// The number of a file in the game's own table.
    func number(ofFile path: String) throws -> Int {
        guard let number = order.firstIndex(of: path) else { throw FormatError("Missing \(path).") }

        return number
    }

    /// Every sector file of an area, by name.
    func sectors(of area: MapArea) -> [String] {
        order.filter { $0.hasPrefix("BG/") && $0.hasSuffix(".IPD") }
            .map { String($0.dropFirst(3).dropLast(4)) }
            .filter { area.sector(named: $0) != nil }
    }

    /// The file that starts at a sector. The game's own tables name the sounds by it.
    func file(atSector sector: Int) throws -> Data {
        guard let entry = entries.values.first(where: { $0.lba == sector && $0.size > 0 }) else {
            throw FormatError("Missing the file at sector \(sector).")
        }
        return try sectors.read(entry.lba, entry.size)
    }

    /// The numbers of every song and sound of the game.
    package func soundCatalog() throws -> SoundCatalog {
        try SoundCatalog(program)
    }

    public func model(_ name: String) throws -> CharacterModel { try model(name, motion: nil) }

    /// - Parameter path: The animations that a scene loads instead of the usual ones.
    func model(_ name: String, motion path: String?) throws -> CharacterModel {
        guard names.contains(name) else { throw FormatError("Unknown character.") }
        let textures = [
            "WRM": "CHARA/WORM", "BIRD": "CHARA/REBIRD", "MTH": "CHARA/MOTH",
            "MAN": "TEST/DEV", "EI": "TEST/EI",
        ]
        let animations = [
            "HERO": "HB_BASE", "BD2": "BIRD", "BLISA": "BLS", "BOS2": "BOS",
            "CLD3": "CLD2", "CLD4": "CLD2", "DARIA": "DA", "DG2": "DOG",
            "LISA": "LS", "PRSD": "PRS", "SIBYL": "SBL", "TDRA": "TDA",
        ]
        let texture = (textures[name] ?? "CHARA/" + name) + ".TIM"
        let animation = path ?? "ANIM/" + (animations[name] ?? name) + ".ANM"
        return try CharacterModel(
            name: name, geometry: file("CHARA/\(name).ILM"),
            texture: file(texture), motion: file(animation),
            texturePath: texture, motionPath: animation)
    }

    /// Every head and every set of clothes of one kind of puppet.
    func puppets(_ species: PuppetSpecies) throws -> [PuppetLook: CharacterModel] {
        let texture = "CHARA/\(species.model).TIM", animation = "ANIM/PRS.ANM"
        let geometry = try file("CHARA/\(species.model).ILM"), image = try file(texture)
        let motion = try file(animation)

        var models = [PuppetLook: CharacterModel]()
        for head in 0..<species.looks.heads {
            for palette in 0..<species.looks.palettes {
                let look = PuppetLook(head: head, palette: palette)
                models[look] = try CharacterModel(
                    name: look.name(of: species.model), geometry: geometry, texture: image, motion: motion,
                    texturePath: texture, motionPath: animation, hiding: look.hidden,
                    paletteOffset: look.paletteOffset)
            }
        }
        return models
    }
}
