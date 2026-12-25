import SH1Assets

/// What the lightning of each boss does and how it sounds, `field_48` of `D_800F48A8` in the decompilation.
struct LightningStyle: Sendable {
    /// The strength of a hit, Q12.
    let damage: Int
    /// The rows of ``LightningAssets/voices`` for a strike that leaves the boss, for a hit and for lightning that
    /// gathers.
    let strikes: [Int], shocks: [Int], gathers: Int

    /// 20 points.
    static let incubator = LightningStyle(damage: 81920, strikes: [2], shocks: [3], gathers: 4)
    /// 30 points.
    static let incubus = LightningStyle(damage: 122_880, strikes: [0, 2], shocks: [1, 3], gathers: 2)
}
