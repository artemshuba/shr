/// A language of the texts: `palLanguageId`. The voices are English in all of them.
package enum TextLanguage: Int, CaseIterable, Codable, Sendable {
    case english, german, french, spanish, italian

    /// The texts of the things: `g_ItemLanguageFileIds`.
    var itemFile: String {
        switch self {
        case .english: "VIN/ITEM_ENG.BIN"
        case .german: "VIN/ITEM_GER.BIN"
        case .french: "VIN/ITEM_FRN.BIN"
        case .spanish: "VIN/ITEM_SPN.BIN"
        case .italian: "VIN/ITEM_ITL.BIN"
        }
    }

    /// The letter in the names of the files with the hints.
    var tipLetter: String {
        switch self {
        case .english: "E"
        case .german: "G"
        case .french: "R"
        case .spanish: "S"
        case .italian: "T"
        }
    }

    /// The overlay of a map with its texts in this language: `g_MapLanguageBaseIds`.
    func file(of map: MapName) -> String {
        guard self != .english else { return map.file }

        return "VIN\(rawValue + 1)/MAP\(map.chapter)_S\(rawValue)\(map.section).BIN"
    }
}
