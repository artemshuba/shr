import AtomicBase

/// Has the shader of an effect compiled before the effect first appears.
///
/// A live frame does not wait for a shader. It draws a plain white surface until the shader is ready, so an effect
/// that starts in the middle of the game would begin as a white rectangle. A still waits and never shows it.
@MainActor
package enum ShaderWarmup {
    /// What to draw instead of the white surface when an effect starts together with its shader. Only a face turned to
    /// the viewer is clear, so the vertices need normals.
    package static let clear = SurfaceProperties(transmission: 1, ior: 1)

    static let nodeName = "Shader warm-up"
    /// In metres. Keeps the empty triangle in view wherever the camera looks.
    private static let reach: Float = 10_000

    /// Draws each shader on a triangle without an area, which asks for the shader and covers no pixel.
    /// - Parameters:
    ///   - parent: Must be visible from the start.
    ///   - blending: Of the materials that use the shaders. Each way of blending is compiled on its own.
    ///   - textures: What the shaders read, if it is anything but plain pictures.
    package static func add(
        _ shaderIDs: [String], to parent: Node, blending: ShaderMaterialRasterBlendMode = .alphaBlend,
        textures: [TextureReference] = []
    ) {
        for id in shaderIDs {
            let point = Vertex(position: .zero, color: .zero, uv: .zero)
            let part = MeshComponent(mesh: Mesh(vertices: [point, point, point]))
            let material = ShaderMaterial(
                shaderID: id, fallbackLightingEnabled: false, rasterBlendMode: blending, cullMode: .none)
            material.textures = textures
            part.material = material
            part.castsShadows = false
            part.boundsPadding = reach
            let node = Node(name: nodeName)
            node.addComponent(part)
            parent.addChild(node)
        }
    }
}
