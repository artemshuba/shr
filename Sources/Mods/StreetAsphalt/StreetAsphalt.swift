import Foundation
import SH1Assets
import SH1Rendering
import SHRendering

/// Other looks for the road: the picture of the disc in a higher resolution, worn asphalt and a physically based
/// material. ``StreetMaterials`` reads them from the player's folder and can add more surfaces.
struct StreetAsphalt: StreetMod {
    let title = "Asphalt"
    let locations = ModLocations.everywhere
    let hasSwitch = false

    func surfaceDetail() throws -> SurfaceDetail? {
        let source = try LayeredMaterial.shaderSource() + "\n" + ModShader.source("AsphaltDetail")
        return SurfaceDetail(function: "asphalt_detail", source: source)
    }

    func surfaces(of map: MapScene, pictures directory: URL?) -> [any StreetSurface] {
        StreetMaterials(directory: directory, pages: map.batches).surfaces
    }
}
