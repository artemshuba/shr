/// An optional addition to the opening street that lives outside the base game.
///
/// The game never asks which mods exist. The app hands them to ``Stage``, which offers each one as an option and gives
/// what it adds the lighting and fog of the street. All of them belong to the Enhanced preset.
package protocol StreetMod: Sendable {
    /// Names the option in the Graphics menu. Unique among the mods.
    var title: String { get }

    /// The shader of a layer over the surfaces of the street, or `nil` for a mod without one. It is compiled into the
    /// shaders of the street, so ``Stage`` asks once at the start.
    func surfaceLayer() throws -> SurfaceLayer?

    /// Builds the addition when the option is first turned on in a location. ``Stage`` keeps it until the next one.
    @MainActor func addition(to street: StreetScene) throws -> StreetAddition
}

extension StreetMod {
    package func surfaceLayer() throws -> SurfaceLayer? { nil }
}
