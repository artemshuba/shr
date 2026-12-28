import SH1Assets

/// What the player chooses in the options of the original: `s_OptionsConfig`, as Settings_RestoreDefaults leaves it.
package struct GameOptions: Codable, Equatable, Sendable {
    package enum BloodColor: Int, CaseIterable, Codable, Sendable { case normal, green, violet, black }

    /// Everything but ``heardMusicVolume``, which only lasts until the game closes.
    private enum CodingKeys: CodingKey {
        case brightness, bindings, screenX, screenY, vibrates, loadsAtOnce, isMono, musicVolume, effectsVolume, language
        case holdsToAim, bloodColor, reversesView, reversesRetreat, reversesRun, aimsForPlayer, usesSelfView
        case bulletFactor, rewards
    }

    package static let brightnessLimits = 0...7
    package static let volumeLimits = 0...128
    /// OPT_SCREEN_POS_X_RANGE and OPT_SCREEN_POS_Y_RANGE
    package static let widthLimits = -11...11, heightLimits = -8...8
    /// The most that a found box of bullets can be worth.
    private static let longestBulletFactor = 6

    package var brightness = 3
    package var bindings = PadBindings.presets[0]
    /// How far the picture is moved, in pixels.
    package var screenX = 0, screenY = 0
    package var vibrates = true
    /// Whether the newest save goes on by itself after the logos.
    package var loadsAtOnce = false
    package var isMono = false
    package var musicVolume = 128
    package var effectsVolume = 128
    /// The volume that the music really has, if it is not its own: the line of the effects gives it theirs as well.
    package var heardMusicVolume: Int?
    package var language = TextLanguage.english

    /// "Press": the weapon is ready as long as the button is held. "Switch" readies and lowers it.
    package var holdsToAim = true
    package var bloodColor = BloodColor.normal
    /// Whether the camera looks ahead without the button instead of with it.
    package var reversesView = false
    /// Whether the directions turn Harry the other way as he walks backward.
    package var reversesRetreat = false
    /// Whether Harry runs without the button instead of with it.
    package var reversesRun = false
    /// Harry aims at the nearest enemy by himself. The original keeps the opposite, `extraAutoAiming`.
    package var aimsForPlayer = false
    /// Whether the search view shows what Harry sees.
    package var usesSelfView = false
    /// Counts from 0, which is x1.
    package var bulletFactor = 0
    /// `extraOptionsEnabled`: the endings that the player has seen, by their bits in `e_GameEndingFlags`.
    package var rewards = 0

    package init() {}

    /// WorldEnv_Apply: what the grey picture over everything adds, in 8-bit levels.
    package var screenLift: Int { brightness * 8 + 4 }
    /// Whether the last two of the extra options are there.
    package var hasRewards: Bool { rewards != 0 }
    /// `g_ExtraOptionsMenu_BulletMultMax`
    package var bulletFactors: Int { 1 + (0..<Self.longestBulletFactor - 1).count { rewards & 1 << $0 != 0 } }
}
