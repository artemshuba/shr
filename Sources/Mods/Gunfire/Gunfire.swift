import AtomicBase
import SH1Rendering

/// Shots with a flame of their own shape each time and smoke that drifts, spreads and takes the light around it.
///
/// It replaces the sprites of the original, whose damage, sounds and timing stay as they are.
struct Gunfire: StreetMod {
    let title = "Gunfire"
    let locations = ModLocations.everywhere
    let needsCombat = true

    func registerShaders(on renderer: MetalRenderer) throws { try GunfireShader.register(on: renderer) }

    func addition(to street: StreetScene) throws -> StreetAddition {
        let effects = GunfireEffects(in: street)
        return StreetAddition(
            node: effects.root, fogMaterials: [effects.material], update: effects.update, replacesGunfire: true)
    }
}
