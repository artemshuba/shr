import Foundation
import SH1Assets
import SH1Rendering
import SHRendering

/// Sharper pictures for the streets and the Café 5to2, from a ``TexturePack``. Harry and the others keep theirs.
///
/// One switch covers all of them. A surface without a picture stays as on the disc.
struct HDTextures: StreetMod, RoomMod {
    /// The title it had first, by which the choices are saved.
    static let id = "Enhanced Textures"
    /// The asphalt of the town.
    private static let road = (page: "THR0001F", palette: 4)

    let id: String = HDTextures.id
    let title = "HD Textures"
    let summary = "Sharper pictures for the town's streets and Café 5to2."
    let needsPictures = true

    func surfaceDetail() throws -> SurfaceDetail? {
        let source = try [
            LayeredMaterial.shaderSource(), ModShader.source("AsphaltDetail"), ModShader.source("HDDetail"),
        ]
        return SurfaceDetail(function: "hd_detail", source: source.joined(separator: "\n"))
    }

    /// The first surface that covers a triangle gets it, so the repainted pages come before the single tiles.
    func surfaces(of map: MapScene, pictures directory: URL?) -> [any StreetSurface] {
        guard let directory else { return [] }

        let pages = Set(map.batches.map(\.texture)), isTown = map.location == .town
        let materials = StreetMaterials(directory: directory, pages: map.batches)
        let counter = isTown ? TexturePack.rooms(beside: directory).flatMap(CafePicture.counterPicture) : nil
        let asphalt = materials[Self.road.page, Self.road.palette]?.repaint?.texture
        let sheets = PageSheet.surfaces(
            in: directory, pages: pages, isTown: isTown, road: asphalt, counter: counter)
        return sheets + TileAssignment.surfaces(in: directory, pages: pages) + materials.surfaces
    }

    @MainActor func addition(to street: StreetScene) throws -> StreetAddition {
        guard street.map.foliage != nil, let directory = street.pictures else { return StreetAddition() }

        return StreetAddition(foliageTexture: PageSheet.treeCrown(in: directory))
    }

    func detail(of location: Location, pictures directory: URL?) -> RoomDetail? {
        guard location == .cafe, let directory else { return nil }

        return CafeArtwork(directory: directory).detail
    }
}
