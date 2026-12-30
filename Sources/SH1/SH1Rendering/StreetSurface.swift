import AtomicBase
import SH1Assets
import SHRendering

/// One palette of the street that a mod can draw in other looks. The Graphics menu offers them beside the original.
package protocol StreetSurface {
    /// Names the choice in the Graphics menu. Surfaces that share a name change together.
    var name: String { get }
    /// The texture on the disc, without its folder and extension, and the row of its palette.
    var page: String { get }
    var palette: Int { get }
    /// What the Enhanced preset chooses, by ``SurfaceLook/name``.
    var presetLook: String { get }

    /// Whether a triangle of the palette belongs to the surface. Several surfaces can share a palette, and the first
    /// one that covers a triangle gets it.
    func covers(_ triangle: ArraySlice<MapScene.Corner>, atlas: Atlas) -> Bool

    /// What ``show(_:on:)`` needs beside the textures of the disc. The ones of a mod are made at once when it is turned
    /// on.
    var textures: [DeferredTexture] { get }

    /// The second texture coordinates for corners in groups of three, or `nil` for those of the disc.
    func coordinates(_ corners: [MapScene.Corner], atlas: Atlas) -> [SIMD2<Float>]?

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

extension StreetSurface {
    package var textures: [DeferredTexture] { [] }
    package func covers(_ triangle: ArraySlice<MapScene.Corner>, atlas: Atlas) -> Bool { true }
    package func coordinates(_ corners: [MapScene.Corner], atlas: Atlas) -> [SIMD2<Float>]? { nil }
}
