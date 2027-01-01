import AtomicBase
import SH1Assets
import SH1Rendering
import SHRendering

/// A palette of a ``PageSheet`` on the street.
struct PageSurface: StreetSurface {
    let sheet: PageSheet
    let layer: PageSheet.Layer
    let repair: PageRepair
    let picture: DeferredTexture
    /// The mask of the sheet, or the picture of ``PageRepair/donor``.
    let mask: DeferredTexture

    var name: String { sheet.name }
    var page: String { sheet.page }
    var palette: Int { layer.palette }
    var presetLook: String { HDLook.upscaled.rawValue }
    var textures: [DeferredTexture] { [picture, mask] }

    func color(at position: SIMD3<Float>) -> Vector3 { Vector3(1, 1, 1) }

    func covers(_ triangle: ArraySlice<MapScene.Corner>, atlas: Atlas) -> Bool {
        atlas.width == sheet.width && atlas.height == sheet.height
    }

    @MainActor func prepare(
        _ material: ShaderMaterial, atlas: Atlas, cullMode: MaterialCullMode
    ) -> [SurfaceLook] {
        HDLook.reserveSlots(of: material)
        let keepsColor = sheet.detailOnly?.contains(palette) == true
        let kind = keepsColor ? HDLook.Kind.pageContrast : .page
        // From the atlas with all palettes to the page.
        material.parameters.vector5 = [
            -Float(palette % atlas.columns), -Float(palette / atlas.columns),
            Float(atlas.atlasWidth) / Float(sheet.width), Float(atlas.atlasHeight) / Float(sheet.height),
        ]
        material.parameters.vector6 = [Float(repair.rawValue), material.parameters.vector1.w, 0, 0]
        material.parameters.vector9 = SIMD4(kind.rawValue, layer.gain.x, layer.gain.y, layer.gain.z)
        if repair == .patrolDoor { addCrest(to: material, atlas: atlas) }
        return [SurfaceLook(name: HDLook.upscaled.rawValue)]
    }

    /// Where the door finds the crest in the atlas with all palettes, and its color.
    @MainActor private func addCrest(to material: ShaderMaterial, atlas: Atlas) {
        let crest = PageRepair.crestPalette
        material.parameters.vector6.z = Float(crest % atlas.columns)
        material.parameters.vector6.w = Float(crest / atlas.columns)
        if let gain = sheet.layers.first(where: { $0.palette == crest })?.gain {
            material.parameters.vector7 = SIMD4(gain, 0)
        }
    }

    @MainActor func show(_ look: String?, on shader: ShaderMaterial) {
        let isShown = HDLook.show(look.flatMap(HDLook.init), textures, on: shader)
        // The street cuts its holes before it asks the mod. A repaint with holes of its own does that itself, and
        // `vector6.y` keeps the threshold of the disc.
        if repair.cutsHoles { shader.parameters.vector1.w = isShown ? 0 : shader.parameters.vector6.y }
    }
}
