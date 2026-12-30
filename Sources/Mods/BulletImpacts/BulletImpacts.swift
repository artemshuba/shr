import AtomicBase
import SH1Rendering

/// The street's answer to bullets that miss: dust and chips from stone, sparks from metal, splinters from wood, and a
/// mark that stays. The original shows and plays nothing there.
struct BulletImpacts: StreetMod {
    /// The title it had first, by which the choices are saved.
    let id = "Surface Impacts"
    let title = "Bullet Impacts"
    let summary = "Dust, sparks, splinters and marks where a bullet misses."
    let locations = ModLocations.everywhere
    let needsCombat = true

    func registerShaders(on renderer: MetalRenderer) throws { try ImpactShader.register(on: renderer) }

    func addition(to street: StreetScene) throws -> StreetAddition {
        let impacts = StreetImpacts(in: street)
        return StreetAddition(
            node: impacts.root, materials: [impacts.marks.material], fogMaterials: [impacts.particleMaterial],
            update: impacts.update)
    }
}
