import simd

/// The lighter that Harry finds in the alley, and the light it gives from then on.
package struct Lighter: Sendable {
    /// D_800DFB5C runs from the darkness to the light of the lighter in half a second of Q12 time.
    private static let fade = 2048

    /// Whether it burns. enablePlayerMatchAnim, which also reddens the rain.
    package private(set) var isBurning = false
    private var fadeTime = 0
    private var flicker = LighterFlicker()
    private var sprite = LighterFlame()

    /// How far its light has replaced the darkness, from 0 to 1.
    package var light: Float { min(1, Float(fadeTime) / Float(Self.fade)) * (1 - flicker.share) }
    /// The flame appears halfway, together with the flags of the new light.
    package var flame: LighterFlame? { fadeTime * 2 >= Self.fade ? sprite : nil }

    package init() {}

    mutating func ignite() { isBurning = true }

    /// Returns true once the light is complete.
    mutating func spread(raw: Int) -> Bool {
        fadeTime += raw
        return fadeTime > Self.fade
    }

    /// - Parameter flickers: Flag 17.
    mutating func update(raw: Int, flickers: Bool, random: inout CombatRandom) {
        if flickers { flicker.update(raw: raw, random: &random) }
        if flame != nil { sprite.update(raw: raw, random: &random) }
    }
}
