import AtomicBase
import Foundation
import SH1Assets

/// An optional addition to the outdoor locations that lives outside the base game.
///
/// The game never asks which mods exist. The app hands them to ``Stage``, which offers each one as an option and gives
/// what it adds the lighting and fog of the street. All of them belong to the Enhanced preset.
package protocol StreetMod: Sendable {
    /// Names the option in the Graphics menu. Unique among the mods.
    var title: String { get }

    /// Whether the menu has a switch for the mod. One that only offers ``surfaces(of:pictures:)`` needs none.
    var hasSwitch: Bool { get }

    /// Whether the option has an effect only with ``LightingMode/enhanced``. The menu then disables it in other modes.
    var needsEnhancedLighting: Bool { get }

    /// Whether the option is offered only in locations where Harry can fight.
    var needsCombat: Bool { get }

    /// Whether the option is offered in interiors too. Their ``StreetScene`` holds the map of the room, and they have
    /// neither a sky nor surfaces for a mod.
    var worksIndoors: Bool { get }

    /// The shader of a layer over the surfaces of the street, or `nil` for a mod without one. It is compiled into the
    /// shaders of the street, so ``Stage`` asks once at the start.
    func surfaceLayer() throws -> SurfaceLayer?

    /// The shader for the looks of ``surfaces(of:pictures:)``, or `nil` for a mod without any. ``Stage`` asks once at the
    /// start.
    func surfaceDetail() throws -> SurfaceDetail?

    /// The surfaces that the mod can draw in other looks. ``Stage`` asks each time it builds the street.
    /// - Parameter directory: The player's own pictures. They are not part of the app.
    func surfaces(of map: MapScene, pictures directory: URL?) -> [any StreetSurface]

    /// Registers the shaders of the mod's own materials. ``Stage`` asks once, before the first addition.
    @MainActor func registerShaders(on renderer: MetalRenderer) throws

    /// Builds the addition when the option is first turned on in a location. ``Stage`` keeps it until the next one,
    /// unless it has an ``StreetAddition/update``. Such an addition starts anew each time the option is turned on.
    @MainActor func addition(to street: StreetScene) throws -> StreetAddition
}

extension StreetMod {
    package var hasSwitch: Bool { true }
    package var needsEnhancedLighting: Bool { false }
    package var needsCombat: Bool { false }
    package var worksIndoors: Bool { false }

    package func surfaceLayer() throws -> SurfaceLayer? { nil }

    package func surfaceDetail() throws -> SurfaceDetail? { nil }

    package func surfaces(of map: MapScene, pictures directory: URL?) -> [any StreetSurface] { [] }

    package func registerShaders(on renderer: MetalRenderer) throws {}

    @MainActor package func addition(to street: StreetScene) throws -> StreetAddition { StreetAddition() }
}
