/// An optional change to the loading screen that lives outside the base game, like a ``StreetMod`` for the streets.
///
/// The app offers each one as an option, which belongs to the Enhanced preset. A run that has begun keeps its look.
package protocol LoadingMod: Sendable {
    /// Names the option on the Mods page. Unique among the mods.
    var title: String { get }

    /// - Parameter style: The look of the original with the changes of the mods that are listed before this one.
    func change(_ style: inout RunStyle)
}
