import SH1Game

/// A page that SHR adds to the options of the game. The screen of the options shows ``page``, so that every page looks
/// and works the same.
struct HostPage {
    enum ID: String {
        case rebuild, graphics, mods
        case developer, locations, combat, opponents
    }

    let id: ID
    let title: String
    /// Whether the first page of the options leads here.
    var isListed = true
    let settings: [HostSetting]

    var page: SettingsPage {
        SettingsPage(id.rawValue, title: title, isListed: isListed, entries: settings.map(\.entry))
    }
}
