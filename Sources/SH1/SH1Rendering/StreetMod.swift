import AtomicBase
import Foundation
import SH1Assets

/// An optional addition to the locations that lives outside the base game.
///
/// The game never asks which mods exist. The app hands them to ``Stage``, which offers each one as an option and gives
/// what it adds the lighting and fog of the street. All of them belong to the Enhanced preset.
package protocol StreetMod: Sendable {
    /// Unique among the mods, except that a ``RoomMod`` can share the switch of a street. The choice of the player is
    /// saved by it, so it stays when the title changes. The title itself serves until then.
    var id: String { get }

    /// Names the option on the Mods page.
    var title: String { get }

    /// What the mod does and where, in a line or two for the menu.
    var summary: String { get }

    /// Whether the menu has a switch for the mod. One that only offers ``surfaces(of:pictures:)`` needs none. The
    /// surfaces of a mod with a switch show their looks only while it is on.
    var hasSwitch: Bool { get }

    /// Whether the option has an effect only with ``LightingMode/enhanced``. The menu then disables it in other modes.
    var needsEnhancedLighting: Bool { get }

    /// Whether the mod only shows pictures that the player installs apart from the game. The menu disables it without.
    var needsPictures: Bool { get }

    /// Whether the option is offered only in locations where Harry can fight.
    var needsCombat: Bool { get }

    /// Where the mod works. The other locations do not offer it.
    var locations: ModLocations { get }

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
    package var id: String { title }
    package var summary: String { "" }
    package var hasSwitch: Bool { true }
    package var needsEnhancedLighting: Bool { false }
    package var needsPictures: Bool { false }
    package var needsCombat: Bool { false }
    package var locations: ModLocations { .everywhere }

    /// What the menu shows.
    package var menuSwitch: ModSwitch {
        ModSwitch(
            id: id, title: title, summary: summary, needsEnhancedLighting: needsEnhancedLighting,
            needsPictures: needsPictures)
    }

    package func surfaceLayer() throws -> SurfaceLayer? { nil }

    package func surfaceDetail() throws -> SurfaceDetail? { nil }

    package func surfaces(of map: MapScene, pictures directory: URL?) -> [any StreetSurface] { [] }

    package func registerShaders(on renderer: MetalRenderer) throws {}

    @MainActor package func addition(to street: StreetScene) throws -> StreetAddition { StreetAddition() }
}
