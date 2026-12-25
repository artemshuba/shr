import Foundation

extension Data {
    func label(_ p: Int) -> String {
        String(decoding: self[p..<p + 8].prefix { $0 != 0 }, as: UTF8.self)
    }

    func signed32(_ p: Int) -> Float { Float(i32(p)) }
}

// LM pointers are relative to the embedded header. IPD pointers start at the file.
struct ModelBank {
    let data: Data
    let base: Int
    let textures: [String]
    let headers: [String: Int]

    init(_ d: Data, base: Int) throws {
        try d.check(base, 20)
        guard d.u16(base) == 0x630 else { throw FormatError("Invalid LM header.") }
        data = d
        self.base = base
        let materials = base + d.u32(base + 4), models = base + d.u32(base + 12)
        let n = d.u8(base + 3), m = d.u8(base + 8)
        try d.check(materials, n * 24)
        try d.check(models, m * 16)
        textures = (0..<n).map { d.label(materials + 24 * $0) }
        var indices = [String: Int]()
        for i in 0..<m {
            let p = models + 16 * i
            indices[d.label(p)] = p
        }
        headers = indices
    }
}
