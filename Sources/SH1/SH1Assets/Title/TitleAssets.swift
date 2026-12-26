import Foundation

/// What the game shows before its first scene: the warning, the logos, the main menu and two movies.
///
/// A class, for the same reason as ``CafeTrack``.
package final class TitleAssets: Sendable {
    package enum Movie: Sendable {
        /// GameState_MovieIntro
        case intro
        /// The same state once the player has seen the best ending.
        case laterIntro
        /// GameState_MovieOpening: a new game begins with it.
        case opening

        fileprivate var path: String {
            switch self {
            case .intro: "XA/C1_20670.XA"
            case .laterIntro: "XA/C2_20670.XA"
            case .opening: "XA/M1_03500.XA"
            }
        }
    }

    /// `D_800A96AC`: the colors of the fog, a word for each density with red in the lowest byte.
    private static let fogTable = 0x800a_96ac, fogColorCount = 256
    /// The number that brings FIRST.VAB, the bank of the main menu.
    private static let ambience = 1
    /// open_main leaves out the last pictures of a movie.
    private static let missingFrames = 7

    package let font: Atlas
    /// "There are violent and disturbing images in this game."
    package let warning: DiscPicture
    package let firstLogo: DiscPicture
    package let secondLogo: DiscPicture
    /// The name of the game and the line at the bottom, one above the other.
    package let title: DiscPicture
    /// From 0 to 255, by the density of the fog.
    package let fogColors: [SIMD3<UInt8>]
    package let saveTexts: SaveTexts
    /// Behind the list of saves.
    package let saveBackground: DiscPicture
    package let options: OptionAssets
    package let sounds: StorySounds
    private let words: [TitleWord: String]
    private let library: Library

    package init(_ library: Library) throws {
        self.library = library
        font = try Atlas.subtitles(library.file("1ST/FONT16.TIM"))
        warning = try library.picture("1ST/2ZANKO_E.TIM")
        firstLogo = try library.picture("1ST/KONAMI.TIM")
        secondLogo = try library.picture("1ST/KONAMI2.TIM")
        title = try library.picture("TIM/TITLE_E.TIM")
        saveTexts = try SaveTexts(library.file("VIN/SAVELOAD.BIN"))
        saveBackground = try library.picture("TIM/SAVELOAD.TIM")
        options = try OptionAssets(library)
        sounds = try StorySounds(ambience: Self.ambience, catalog: library.soundCatalog(), library: library)
        words = try Dictionary(
            uniqueKeysWithValues: TitleWord.allCases.map { ($0, try library.program.text(at: $0.rawValue)) })

        let program = library.program, table = program.offset(of: Self.fogTable)
        try program.data.check(table, Self.fogColorCount * 4)
        fogColors = (0..<Self.fogColorCount).map { density in
            let color = table + density * 4
            return SIMD3((0..<3).map { UInt8(program.data.u8(color + $0)) })
        }
    }

    package subscript(word: TitleWord) -> String { words[word] ?? "" }

    /// Reads the whole movie, which takes a moment.
    package func movie(_ movie: Movie) throws -> StoryMedia {
        try library.storyMedia(movie: movie.path, commands: [], leavingOut: Self.missingFrames)
    }
}
