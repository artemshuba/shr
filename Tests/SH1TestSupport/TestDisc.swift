import Foundation
import SH1Assets
import Testing

/// The private PAL image for tests that read original data.
///
/// Decoding a street or the combat assets takes far longer than most tests, and neither can change afterwards. So each
/// test process loads them once. A test that checks loading itself can still call `Library` directly.
package enum TestDisc {
    private struct MissingDisc: Error {}

    private struct MapKey: Hashable {
        let location: Location
        let loadStory: Bool
    }

    /// Unset or empty means that no disc is available.
    package static let url: URL? = {
        guard let path = ProcessInfo.processInfo.environment[variable], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path)
    }()

    private static let variable = "SH_DISC"

    private static let sharedLibrary = LoadedOnce {
        guard let url else { throw MissingDisc() }
        return try Library(url: url)
    }

    private static let sharedCombatAssets = LoadedOnce { try CombatAssets(library()) }

    /// The places that have tests of their own.
    package static let locations: [Location] = [.opening, .cafe, .town, .boilerRoom]

    private static let sharedMaps: [MapKey: LoadedOnce<MapScene>] = {
        let keys = Location.all.flatMap { location in
            [true, false].map { MapKey(location: location, loadStory: $0) }
        }
        return Dictionary(
            uniqueKeysWithValues: keys.map { key in
                (key, LoadedOnce { try library().map(key.location, loadStory: key.loadStory) })
            })
    }()

    package static func library() throws -> Library { try sharedLibrary.value() }

    package static func combatAssets() throws -> CombatAssets { try sharedCombatAssets.value() }

    /// The same scene as `Library.map(_:loadStory:)`.
    package static func map(_ location: Location, loadStory: Bool = true) throws -> MapScene {
        guard let map = sharedMaps[MapKey(location: location, loadStory: loadStory)] else {
            preconditionFailure("Every location has a slot.")
        }

        return try map.value()
    }
}

extension Trait where Self == ConditionTrait {
    /// Skips a test when `SH_DISC` does not name a disc image.
    package static var needsDisc: Self {
        .enabled(if: TestDisc.url != nil, "SH_DISC is not set")
    }
}
