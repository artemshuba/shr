import AtomicBase
import Metal
import SH1Assets
import SHRendering

/// Artwork for the surfaces of one interior. The disc always determines the cutouts.
package struct RoomDetail {
    /// How one palette uses its artwork before lighting.
    package struct Surface {
        package enum Mode {
            /// A repeating linear multiplier that preserves the painted light on the disc.
            case multiply
            /// Display RGB with the edges clamped, for artwork with its own colors and shading.
            case replaceColor
        }

        package let palette: TexturePalette
        package let layer: DeferredTexture
        let mode: Mode
        let coordinates: (MapScene.Corner, Atlas) -> SIMD2<Float>

        /// - Parameters:
        ///   - layer: Supply linear multipliers or raw display RGB according to `mode`.
        ///   - mode: Only multipliers use the magnitude of ``RoomDetail/strength``.
        ///   - coordinates: Where a corner lies in the layer, where 1 is its whole width or height.
        package init(
            _ palette: TexturePalette, layer: DeferredTexture, mode: Mode = .multiply,
            coordinates: @escaping (MapScene.Corner, Atlas) -> SIMD2<Float>
        ) {
            self.palette = palette
            self.layer = layer
            self.mode = mode
            self.coordinates = coordinates
        }
    }

    /// ``OpeningFog`` with the added detail.
    static let shaderID = "shr.room.detail"
    /// Of the artwork among the textures of a material. That of the disc comes first.
    static let slot = 1

    /// The ``ModSwitch/id`` of the mod.
    let mod: String
    let strength: Float
    let surfaces: [Surface]

    /// - Parameters:
    ///   - mod: The ``ModSwitch/id`` of the mod that it belongs to.
    ///   - strength: What a value of 1 in the layers stands for. Above 1, they can brighten the texture too.
    package init(mod: String, strength: Float, surfaces: [Surface]) {
        self.mod = mod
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
