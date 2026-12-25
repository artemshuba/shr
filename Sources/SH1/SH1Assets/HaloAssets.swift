import Foundation

/// The light around the boss at the end of MAP7_S03, in the fights and in the scenes.
package struct HaloAssets: Sendable {
    /// Offsets in MAP7_S03.BIN, with the names of the decompilation.
    private enum Offset {
        /// `D_800ED274`
        static let presets = 0x23bc4
        /// `D_800ED744`
        static let profile = 0x24094
    }

    /// The rows of the fights and of their ends. The others hang on the people of the story.
    private static let rows = Array(6...8) + Array(10...17)
    private static let profileSteps = 9

    /// The rows of the table, by their numbers.
    package let presets: [Int: HaloPreset]
    /// How bright the light is from its middle to its edge, in even steps. Q12
    package let profile: [Int]

    /// - Parameter map: MAP7_S03.BIN.
    init(_ map: Data) throws {
        presets = try Dictionary(
            uniqueKeysWithValues: Self.rows.map {
                ($0, try HaloPreset(map, at: Offset.presets + $0 * HaloPreset.rowSize))
            })
        try map.check(Offset.profile, Self.profileSteps * 4)
        profile = (0..<Self.profileSteps).map { map.i32(Offset.profile + $0 * 4) }

        guard profile.first == 0x14cc, profile.last == 0 else {
            throw FormatError("Unexpected light around the boss in MAP7_S03.")
        }
    }
}
