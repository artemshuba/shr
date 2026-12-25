import AtomicBase
import Metal
import SH1Assets

/// Finer patterns that a ``RoomMod`` lays over the surfaces of one interior. The texture of the disc keeps its colors,
/// painted light and holes.
package struct RoomDetail {
    /// The pattern of one palette.
    package struct Surface {
        let palette: TexturePalette
        let layer: TextureReference
        let coordinates: (MapScene.Corner, Atlas) -> SIMD2<Float>

        /// - Parameters:
        ///   - layer: Repeats. It multiplies the linear light of the texture, after ``RoomDetail/strength``.
        ///   - coordinates: Where a corner lies in the layer, where 1 is its whole width or height.
        package init(
            _ palette: TexturePalette, layer: TextureReference,
            coordinates: @escaping (MapScene.Corner, Atlas) -> SIMD2<Float>
        ) {
            self.palette = palette
            self.layer = layer
            self.coordinates = coordinates
        }
    }

    /// ``OpeningFog`` with the added detail.
    static let shaderID = "shr.room.detail"

    let title: String
    let strength: Float
    let surfaces: [Surface]

    /// - Parameters:
    ///   - title: Names the option in the Graphics menu. Unique among the mods.
    ///   - strength: What a value of 1 in the layers stands for. Above 1, they can brighten the texture too.
    package init(title: String, strength: Float, surfaces: [Surface]) {
        self.title = title
        self.strength = strength
        self.surfaces = surfaces
    }

    static var shaders: SurfaceShaders {
        get throws {
            let source = try OpeningFog.shader("RoomDetail")
            return SurfaceShaders(detail: SurfaceDetail(function: "room_detail", source: source))
        }
    }

    @MainActor static func register(on renderer: MetalRenderer) throws {
        try OpeningFog.register(on: renderer, id: shaderID, shaders: shaders)
    }
}
