import SH1Game
import SHCore
import simd

/// What happens in the street during one frame, for the update of a ``StreetAddition``.
package struct StreetFrame {
    /// The camera, relative to ``StreetScene/origin``.
    package let view: CameraView
    /// The latest bullets that reached no enemy. `nil` without combat.
    package let strayShots: StrayShots?
    /// The latest shots and puffs of exhaust. `nil` without combat.
    package let discharges: Discharges?
    /// The latest hits that drew blood. `nil` without combat.
    package let wounds: Wounds?
    /// The flash of the last shot while the game shows it. Its muzzle follows Harry's hand.
    package let flash: CombatEffects.Flash?
    /// Seconds of the game's clock, which stands still in a pause and can start over.
    package let time: Double
    /// Where Harry and the enemies stand, in the coordinates of the disc. Harry comes first.
    package let walkers: [SIMD3<Float>]
    /// The light on what floats in the air.
    package let light: AirLight
    /// The wind of the mods that are on. `nil` without such a mod.
    package internal(set) var wind: AirFlow?

    /// - Parameters:
    ///   - combat: The fight in this frame, if there is one.
    ///   - strayShots: Replaces those of `combat`.
    init(
        view: CameraView, combat: CombatScene? = nil, strayShots: StrayShots? = nil, time: Double,
        walkers: [SIMD3<Float>], light: AirLight = AirLight()
    ) {
        self.init(
            view: view, effects: combat?.effects, strayShots: strayShots ?? combat?.strayShots, time: time,
            walkers: walkers, light: light)
    }

    init(
        view: CameraView, effects: CombatEffects?, strayShots: StrayShots? = nil, time: Double,
        walkers: [SIMD3<Float>] = [], light: AirLight = AirLight()
    ) {
        self.view = view
        self.strayShots = strayShots
        discharges = effects?.discharges
        wounds = effects?.wounds
        flash = effects?.flash
        self.time = time
        self.walkers = walkers
        self.light = light
    }
}
