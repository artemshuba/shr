import AtomicBase
import SH1Rendering

/// Hits that throw blood along the way of the bullet, in drops that fall and a splash that tears apart.
///
/// It replaces the spray of the original. The stains and pools, the damage and the sounds stay as they are.
struct BloodSpray: StreetMod {
    /// The title it had first, by which the choices are saved.
    let id = "Blood"
    let title = "Blood Spray"
    let summary = "Hits throw blood the way the bullet went."
    let locations = ModLocations.everywhere
    let needsCombat = true

    func registerShaders(on renderer: MetalRenderer) throws { try BloodShader.register(on: renderer) }

    func addition(to street: StreetScene) throws -> StreetAddition {
        let effects = BloodEffects(in: street)
        return StreetAddition(
            node: effects.root, fogMaterials: [effects.material], update: effects.update, replacesSpray: true)
    }
}
