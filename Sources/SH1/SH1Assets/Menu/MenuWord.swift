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
