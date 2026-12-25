import Foundation

/// The files of a character in the game's own table, `CHARA_FILE_INFOS`.
struct CharacterFiles {
    /// The place of the table in SLES-01514, and the size of a row.
    static let table = 0x800a_8cd8, rowSize = 16
    /// Where a row has its `materialBlendMode`, and the bits before that.
    static let blendMode = 6, blendModeShift = 10

    /// By their numbers.
    let motion, geometry, texture: Int

    /// - Parameter character: `e_CharaId`
    init(_ character: Int, in program: GameProgram) throws {
        let row = program.offset(of: Self.table) + character * Self.rowSize
        try program.data.check(row, Self.rowSize)
        motion = program.data.i16(row)
        geometry = program.data.i16(row + 2)
        texture = program.data.i16(row + 4)
    }
}

extension Library {
    /// A character of the story, by its `e_CharaId`.
    func storyCharacter(_ character: Int) throws -> CharacterModel {
        let files = try CharacterFiles(character, in: program)
        let geometry = try path(ofFile: files.geometry), texture = try path(ofFile: files.texture)
        let motion = try path(ofFile: files.motion)
        let name = geometry.split(separator: "/").last?.split(separator: ".").first ?? ""
        return try CharacterModel(
            name: String(name), geometry: file(geometry), texture: file(texture), motion: file(motion),
            texturePath: texture, motionPath: motion)
    }
}
