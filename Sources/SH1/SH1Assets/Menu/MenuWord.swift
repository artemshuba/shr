import Foundation

/// The words of the menus, by their addresses in the main program. Those with a translation have the English one.
package enum MenuWord: Int, CaseIterable, Sendable {
    // The five places of the inventory and its command box.
    case equipment = 0x8002_736c, exit = 0x8002_7378, options = 0x8002_7380, map = 0x8002_7388
    case command = 0x8002_738c, status = 0x8002_7394
    // The commands.
    case use = 0x8002_6d3c, equip = 0x8002_6d40, unequip = 0x8002_6d48, reload = 0x8002_6d50
    case on = 0x8002_6d60, off = 0x8002_6d64, look = 0x8002_6d68
    // Why something does not work.
    case tooDarkForMap = 0x8002_6e08, noMap = 0x8002_6e2c
    case cannotUse = 0x8002_7484, tooDarkForItem = 0x8002_7500
    // Next to the name of a thing.
    case isOn = 0x8002_762c, isOff = 0x8002_7634, isUsable = 0x8002_763c
    // The question after the results: D_80026BB8 and D_80026BCC. The decompilation has no names for the words below.
    case okToSave = 0x8002_6bb8, yesOrNo = 0x8002_6bcc
    case nextGame = 0x8002_6be0, nextNormal = 0x8002_6bf0, nextHard = 0x8002_6bf8
    // The results: the strings of Ranking_DisplayInfo.
    case gameResult = 0x8002_aa14, mode = 0x8002_aa20, easy = 0x8002_aa28, normal = 0x8002_aa30, hard = 0x8002_aa38
    case saves = 0x8002_aa40, continues = 0x8002_aa48
    case totalTime = 0x8002_aa54, hours = 0x8002_aa60, minutes = 0x8002_aa64, seconds = 0x8002_aa68
    case point = 0x8002_aa6c, kilometres = 0x8002_aa70, walked = 0x8002_aa74, ran = 0x8002_aa88
    case items = 0x8002_aa9c, slash = 0x8002_aaa4, plus = 0x8002_aaa8, open = 0x8002_ac20, close = 0x8002_ac24
    case gameClear = 0x8002_aaac, ending = 0x8002_aab8, goodPlus = 0x8002_aac0, good = 0x8002_aac8
    case badPlus = 0x8002_aad0, bad = 0x8002_aad8, ufo = 0x8002_aadc
    case shootingKills = 0x8002_aaf4, fightingKills = 0x8002_ab18, shootingStyle = 0x8002_ab3c
    case shortShots = 0x8002_ab4c, middleShots = 0x8002_ab60, longShots = 0x8002_ab74, blindShots = 0x8002_ab88
    case rank = 0x8002_aae0, star = 0x8002_aaf0

    /// Only why there is no paper map comes in all languages: Inventory_UnavailableMapTextDraw.
    func address(in language: TextLanguage) -> Int {
        switch (self, language) {
        case (.tooDarkForMap, .german): 0x8002_6e54
        case (.tooDarkForMap, .french): 0x8002_6ea8
        case (.tooDarkForMap, .spanish): 0x8002_6efc
        case (.tooDarkForMap, .italian): 0x8002_6f50
        case (.noMap, .german): 0x8002_6e7c
        case (.noMap, .french): 0x8002_6ed4
        case (.noMap, .spanish): 0x8002_6f2c
        case (.noMap, .italian): 0x8002_6f7c
        default: rawValue
        }
    }
}

extension GameProgram {
    private static let longestText = 256

    /// A text that ends with a zero.
    func text(at address: Int) throws -> String {
        let start = offset(of: address)
        try data.check(start, 1)
        let end = min(data.count, start + Self.longestText)
        guard let stop = (start..<end).first(where: { data[$0] == 0 }) else { throw FormatError("Endless text.") }

        return String(consoleBytes: data[start..<stop])
    }
}
