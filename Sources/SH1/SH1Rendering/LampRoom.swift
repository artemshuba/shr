import AtomicBase
import Metal
import simd

/// The dark rooms of Enhanced under Harry's flashlight, drawn by `lamp_room_surface` in LitSurface.metal.
///
/// The original lamp leaves some light on every surface around its beam, whatever way it faces, `func_80057658`. The
/// lights of ``StreetLights`` do not, so the far side of a table or an ashtray would be black.
@MainActor
enum LampRoom {
    static let id = "shr.room.lamp"

    /// Whether a shader reads what ``light(_:lamp:share:)`` sets.
    static func draws(_ material: ShaderMaterial) -> Bool {
        material.shaderID == id || material.shaderID == LitSurface.lampID
    }

    /// For the textures of the disc. ``LitSurface/lampID`` draws the looks of a mod.
    static func register(on renderer: MetalRenderer) throws {
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(
                shaderID: id, fragmentFunctionName: "lamp_room_surface",
                library: LitSurface.library(on: renderer)))
    }

    /// Sets the lamp where ``OpeningLight/apply(to:enhanced:masked:)`` leaves it out for Enhanced.
    ///
    /// - Parameter share: The strength of the original lamp. Zero while it is off.
    static func light(_ material: ShaderMaterial, lamp: NightStreet.Lamp, share: Float) {
        material.parameters.vector2 = SIMD4(lamp.position, material.parameters.vector2.w)
        material.parameters.vector15 = SIMD4(lamp.direction * share, material.parameters.vector15.w)
    }
}
