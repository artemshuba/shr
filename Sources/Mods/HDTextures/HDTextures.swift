import Foundation
import SH1Assets
import SH1Rendering
import SHRendering

/// Sharper pictures for the streets and the Café 5to2, from the player's folder. Harry and the others keep theirs.
///
/// One switch covers all of them. A surface without a picture stays as on the disc.
struct HDTextures: StreetMod, RoomMod {
    /// The title it had first, by which the choices are saved.
    static let id = "Enhanced Textures"

    let id: String = HDTextures.id
    let title = "HD Textures"
    let summary = "Sharper pictures for the town's streets and Café 5to2."

    func surfaceDetail() throws -> SurfaceDetail? {
        let source = try LayeredMaterial.shaderSource() + "\n" + ModShader.source("AsphaltDetail")
        return SurfaceDetail(function: "asphalt_detail", source: source)
    }

    func surfaces(of map: MapScene, pictures directory: URL?) -> [any StreetSurface] {
        guard let directory else { return [] }

        return StreetMaterials(directory: directory, pages: map.batches).surfaces
    }

    func detail(of location: Location, pictures directory: URL?) -> RoomDetail? {
        guard location == .cafe, let directory else { return nil }

        return CafePatterns(directory: directory).detail
    }
}
