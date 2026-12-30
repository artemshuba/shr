/// An optional change to the loading screen that lives outside the base game, like a ``StreetMod`` for the streets.
///
/// The app offers each one as an option, which belongs to the Enhanced preset. A run that has begun keeps its look.
package protocol LoadingMod: Sendable {
    /// Unique among the mods. See ``StreetMod/id``.
    var id: String { get }

    /// Names the option on the Mods page.
    var title: String { get }

    /// What the mod does, in a line or two for the menu.
    var summary: String { get }

    /// - Parameter style: The look of the original with the changes of the mods that are listed before this one.
    func change(_ style: inout RunStyle)
}

extension LoadingMod {
    package var id: String { title }
    package var summary: String { "" }

    /// What the menu shows.
    package var menuSwitch: ModSwitch { ModSwitch(id: id, title: title, summary: summary) }
}
