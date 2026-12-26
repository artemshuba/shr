import Foundation

/// What the inventory, the paper map and the save menu show. All maps have the same, except for a few models whose
/// colors follow the chapter.
///
/// A class, for the same reason as ``CafeTrack``.
package final class MenuAssets: Sendable {
    /// Harry's face on the status screen, `g_HealthPortraitImg`.
    private static let portraitFile = "ITEM/HEROPIC2.TIM"
    private static let portraitOrigin = SIMD2(16, 0), portraitSize = SIMD2(84, 134)
    /// The pictures of Inventory_Update.
    private static let pictures: [StoryItem: String] = [
        .keyOfLion: "LION", .keyOfWoodman: "KIKORI", .keyOfScarecrow: "KAKASHI", .keyOfOphiel: "LAST_A",
        .keyOfHagith: "LAST_B", .keyOfPhaleg: "LAST_C", .keyOfBethor: "LAST_D", .keyOfAratron: "LAST_E",
        .gordonKey: "K_GORDON", .kaufmannKey: "MOTEL", .antiqueShopKey: "ANTIQUE", .classroomKey: "KEY_OF_2",
        .noteToSchool: "TOSCHOOL", .noteDoghouse: "STKENNEL", .receipt: "RECEIPT",
    ]

    /// The files with the marks for the paper maps count from this one.
    private static let firstMarks = "TIM/MR_0TOWN.TIM"

    /// The texts of the menus that stand over the world, by their messages: `e_MapMsgIdx`.
    package enum Notice: Int, CaseIterable, Sendable { case saveGame = 2, noMap = 4, tooDarkForMap = 5 }

    package let font: Atlas
    package let portrait: DiscPicture
    package let texts: [StoryItem: ItemTexts.Text]
    package let paperMaps: PaperMapTables
    package let notices: [Notice: [StoryPage]]
    package let saveTexts: SaveTexts
    /// Behind the list of saves.
    package let saveBackground: DiscPicture
    package let options: OptionAssets
    private let words: [MenuWord: String]
    private let map: MapName
    private let library: Library

    init(_ map: MapName, texts messages: MapMessages, language: TextLanguage, in library: Library) throws {
        self.map = map
        self.library = library
        font = try Atlas.subtitles(library.file("1ST/FONT16.TIM"))
        portrait = try library.picture(Self.portraitFile, origin: Self.portraitOrigin, size: Self.portraitSize)
        texts = try ItemTexts(library.file(language.itemFile)).texts
        saveTexts = try SaveTexts(library.file("VIN/SAVELOAD.BIN"))
        saveBackground = try library.picture("TIM/SAVELOAD.TIM")
        options = try OptionAssets(library)
        paperMaps = try PaperMapTables(library.program)
        notices = try Dictionary(
            uniqueKeysWithValues: Notice.allCases.map { ($0, try StoryPage.group(from: $0.rawValue, in: messages)) })
        words = try Dictionary(
            uniqueKeysWithValues: MenuWord.allCases.map { ($0, try library.program.text(at: $0.address(in: language))) }
        )
    }

    package subscript(word: MenuWord) -> String { words[word] ?? "" }

    /// The letters in the name and in the description of each thing.
    package var letters: [StoryItem: (name: Int, text: Int)] {
        texts.mapValues { (ItemTexts.letters(in: $0.name), ItemTexts.letters(in: $0.description)) }
    }

    package func model(of item: StoryItem) -> ItemModel? { try? ItemModel(item, map: map, in: library) }

    /// What the command "Look" shows.
    package func picture(of item: StoryItem) -> DiscPicture? {
        Self.pictures[item].flatMap { try? library.picture("TIM/\($0).TIM") }
    }

    /// The picture of a paper map, whose pixels are half a line high.
    package func paperMap(_ map: Int) -> DiscPicture? { library.paperMap(map) }

    /// What Harry writes on a paper map. Its colors are what the ink takes away from the paper.
    package func marks(on map: Int) -> DiscPicture? {
        guard let first = try? library.number(ofFile: Self.firstMarks), let offset = paperMaps.markFile(of: map) else {
            return nil
        }

        return (try? library.path(ofFile: first + offset)).flatMap { try? library.picture($0) }
    }
}

extension Library {
    /// The files with the paper maps count from this one.
    private static let firstPaperMap = "TIM/MP_0TOWN.TIM"

    /// - Parameter map: A value of `e_PaperMapIdx`.
    func paperMap(_ map: Int) -> DiscPicture? {
        guard let first = try? number(ofFile: Self.firstPaperMap), let offset = try? program.paperMapFile(map) else {
            return nil
        }

        return (try? path(ofFile: first + offset)).flatMap { try? picture($0) }
    }
}
