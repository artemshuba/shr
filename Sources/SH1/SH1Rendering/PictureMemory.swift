import AtomicBase
import Metal

/// What a shader reads and writes to keep a picture: a texture with a tile for every sample.
///
/// The tiles take the place of the layers of an array. The engine leaves the texture bound for the materials that it
/// draws next, also for the plain surface that stands in for a shader until that is ready. Those expect a texture
/// without layers at the same place, and Metal stops at any other.
@MainActor
struct PictureMemory {
    /// Where a shader finds a sample. A tile is as large as the picture, and `layout` is ``layout``.
    static let shader = """

        static inline uint2 picture_place(uint2 pixel, uint tile, float4 layout) {
            uint columns = max(uint(layout.w), 1u);
            return pixel + uint2(tile % columns, tile / columns) * uint2(layout.xy);
        }

        """
    /// Samples beside each other. Two rows for each picture keep the texture within what a GPU can hold, for a window
    /// of 6K as well.
    private static let columns = 2
    /// Pixels along a side that every supported GPU can hold.
    private static let longestSide = 16_384

    let texture: any MTLTexture
    /// For the shader.
    let material: TextureReference
    /// The size of a picture in pixels, its samples, and how many tiles stand beside each other.
    let layout: SIMD4<Float>

    /// - Parameters:
    ///   - size: Of a picture, in pixels.
    ///   - pictures: How many of them have room.
    init?(_ label: String, size: SIMD2<Int>, pictures: Int, on renderer: MetalRenderer) {
        guard size.x > 0, size.y > 0 else { return nil }

        let samples = max(1, renderer.rasterSampleCount), columns = min(samples, Self.columns)
        let rows = (samples * pictures + columns - 1) / columns
        guard max(size.x * columns, size.y * rows) <= Self.longestSide else { return nil }

        let descriptor = MTLTextureDescriptor()
        descriptor.pixelFormat = .rgba8Unorm
        descriptor.width = size.x * columns
        descriptor.height = size.y * rows
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        guard let texture = renderer.device.makeTexture(descriptor: descriptor) else { return nil }

        texture.label = label
        self.texture = texture
        material = .external(ExternalTextureHandle(texture: texture), colorEncoding: .linear)
        layout = [Float(size.x), Float(size.y), Float(samples), Float(columns)]
    }

    /// Has the shader of a layer compiled, with the smallest memory that it can be drawn with.
    static func warmUp(_ shaderID: String, under parent: Node, on renderer: MetalRenderer) {
        guard let memory = PictureMemory("Shader warm-up", size: [1, 1], pictures: 1, on: renderer) else { return }

        ShaderWarmup.add([shaderID], to: parent, textures: [memory.material])
    }

    /// Whether the memory is for pictures of this size.
    func fits(_ size: SIMD2<Int>) -> Bool { layout.x == Float(size.x) && layout.y == Float(size.y) }
}
