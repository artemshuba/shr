/// A picture that the game shows as it starts, and how it comes and goes.
package enum BootPicture: CaseIterable, Sendable {
    /// main: the warning about the violence in the game.
    case warning
    /// GameState_KonamiLogo and GameState_KcetLogo
    case firstLogo, secondLogo

    /// Pictures from the beginning until it goes away by itself.
    ///
    /// The logos check for three seconds. The warning stays for as long as the console loads the program and two sound
    /// banks, which PAL SLES-01514 in PCSX-Redux took this long for.
    var length: Int {
        switch self {
        case .warning: 298
        case .firstLogo, .secondLogo: 150
        }
    }

    /// Whether any button that is down ends the picture in the original. The console is still loading behind the warning
    /// and reads none.
    var readsButtons: Bool { self != .warning }

    /// Shares of the picture in a second.
    ///
    /// The loops of the logos leave `g_DeltaTimeRaw` as the last picture before them has set it. That one waits for a
    /// file, so it is long. These are the levels that the running original takes away in a picture.
    var revealSpeed: Double {
        switch self {
        case .warning: Self.speed(levels: 64)
        case .firstLogo: Self.speed(levels: 48)
        case .secondLogo: Self.speed(levels: 54)
        }
    }

    /// The warning goes away faster than it comes.
    var coverSpeed: Double { self == .warning ? Self.speed(levels: 152) : revealSpeed }

    var next: Self? {
        switch self {
        case .warning: .firstLogo
        case .firstLogo: .secondLogo
        case .secondLogo: nil
        }
    }

    /// The speed of a fade that changes so many of 4096 levels in each of 50 pictures.
    private static func speed(levels: Int) -> Double { Double(levels) / 4096 * 50 }
}
