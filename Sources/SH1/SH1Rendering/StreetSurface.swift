import AtomicBase
import SH1Assets

/// One palette of the street that a mod can draw in other looks. The Graphics menu offers them beside the original.
package protocol StreetSurface {
    /// Names the choice in the Graphics menu. Surfaces that share a name change together.
    var name: String { get }
    /// The texture on the disc, without its folder and extension, and the row of its palette.
    var page: String { get }
    var palette: Int { get }
    /// What the Enhanced preset chooses, by ``SurfaceLook/name``.
    var presetLook: String { get }

    /// The vertex color for the standard materials of the looks. The shader of the street ignores it.
    /// - Parameter position: In metres in the coordinates of the disc.
    func color(at position: SIMD3<Float>) -> Vector3

    /// Binds what the mod's ``SurfaceDetail`` reads to one material, still in the original look.
    /// - Returns: The looks that this material can have.
    @MainActor func prepare(_ shader: ShaderMaterial, atlas: Atlas, cullMode: MaterialCullMode) -> [SurfaceLook]

    /// Changes a prepared material.
    /// - Parameter look: One of the names from ``prepare(_:atlas:cullMode:)``, or `nil` for the original.
    @MainActor func show(_ look: String?, on shader: ShaderMaterial)
}
