import AtomicBase
import SH1Rendering

/// Shots with a flame of their own shape each time and smoke that drifts, spreads and takes the light around it.
///
/// It replaces the sprites of the original, whose damage, sounds and timing stay as they are.
struct MuzzleFlashAndSmoke: StreetMod {
    /// The title it had first, by which the choices are saved.
    let id = "Gunfire"
    /// The sign & in the font of the disc has a gap only on its left, so a second space follows it.
    let title = "Muzzle Flash &  Smoke"
    let summary = "New flames and smoke for guns, chainsaw and drill."
    let locations = ModLocations.everywhere
    let needsCombat = true

    func registerShaders(on renderer: MetalRenderer) throws { try GunfireShader.register(on: renderer) }

    func addition(to street: StreetScene) throws -> StreetAddition {
        let effects = GunfireEffects(in: street)
        return StreetAddition(
            node: effects.root, fogMaterials: [effects.material], update: effects.update, replacesGunfire: true)
    }
}
