import AtomicBase
import SH1Rendering
import SHRendering

/// The looks of the surfaces with a picture of their own, and where `hd_detail` in HDDetail.metal finds it.
enum HDLook: String {
    case upscaled = "Upscaled", layered = "Layered"

    /// What `vector9.x` tells the shader about a surface.
    enum Kind: Float {
        case paving = 1, tile, page, pageContrast
    }

    /// The slots of the pictures come after that of the page of the disc.
    private static let firstSlot = 1, slotCount = 2

    /// Keeps the slots until the pictures are there.
    @MainActor static func reserveSlots(of material: ShaderMaterial) {
        guard let page = material.textures.first else { return }

        material.textures = [page] + Array(repeating: page, count: slotCount)
    }

    /// Shows a look, or the disc without one or without its pictures.
    @discardableResult
    @MainActor static func show(_ look: Self?, _ pictures: [DeferredTexture], on material: ShaderMaterial) -> Bool {
        let references = look == nil ? [] : pictures.compactMap(\.reference)
        let isShown = look != nil && references.count == pictures.count
        for (index, reference) in references.enumerated() where isShown {
            material.textures[firstSlot + index] = reference
        }
        material.parameters.vector4.x = isShown ? (look == .layered ? 2 : 1) : 0
        return isShown
    }
}
