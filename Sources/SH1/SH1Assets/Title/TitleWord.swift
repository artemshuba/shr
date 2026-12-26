/// The words of the main menu, by their addresses in the main program.
package enum TitleWord: Int, CaseIterable, Sendable {
    case load = 0x8002_6014, resume = 0x8002_6008, start = 0x8002_6000, options = 0x8002_5ff8
    // The difficulties.
    case easy = 0x8002_6044, normal = 0x8002_603c, hard = 0x8002_6034
}
