import AtomicBase

/// An optional addition to the opening street that lives outside the base game.
///
/// The game never asks which mods exist. The app hands them to ``Stage``, which offers each one as an option and gives
/// what it adds the lighting and fog of the street. All of them belong to the Enhanced preset.
package protocol StreetMod: Sendable {
    /// Names the option in the Graphics menu. Unique among the mods.
    var title: String { get }

    /// Whether the option has an effect only with ``LightingMode/enhanced``. The menu then disables it in other modes.
    var needsEnhancedLighting: Bool { get }

    /// Whether the option is offered only in locations with combat.
    var needsCombat: Bool { get }

    /// The shader of a layer over the surfaces of the street, or `nil` for a mod without one. It is compiled into the
    /// shaders of the street, so ``Stage`` asks once at the start.
    func surfaceLayer() throws -> SurfaceLayer?

    /// Registers the shaders of the mod's own materials. ``Stage`` asks once, before the first addition.
    @MainActor func registerShaders(on renderer: MetalRenderer) throws

    /// Builds the addition when the option is first turned on in a location. ``Stage`` keeps it until the next one,
    /// unless it has an ``StreetAddition/update``. Such an addition starts anew each time the option is turned on.
    @MainActor func addition(to street: StreetScene) throws -> StreetAddition
}

extension StreetMod {
    package var needsEnhancedLighting: Bool { false }
    package var needsCombat: Bool { false }

    package func surfaceLayer() throws -> SurfaceLayer? { nil }

    package func registerShaders(on renderer: MetalRenderer) throws {}
}
