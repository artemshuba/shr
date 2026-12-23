import Foundation
import SH1Assets
import Testing

/// The private PAL image for tests that read original data.
package enum TestDisc {
    private struct MissingDisc: Error {}

    private static let variable = "SH_DISC"

    /// Unset or empty means that no disc is available.
    package static let url: URL? = {
        guard let path = ProcessInfo.processInfo.environment[variable], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path)
    }()

    package static func library() throws -> Library {
        guard let url else { throw MissingDisc() }
        return try Library(url: url)
    }
}

extension Trait where Self == ConditionTrait {
    /// Skips a test when `SH_DISC` does not name a disc image.
    package static var needsDisc: Self {
        .enabled(if: TestDisc.url != nil, "SH_DISC is not set")
    }
}
