import AtomicBase
import Metal

/// What a shader reads and writes to keep a picture: a texture with a layer for every sample.
@MainActor
struct PictureMemory {
    let texture: any MTLTexture
    /// For the shader. Metal stops when a shader that expects layers is drawn with anything else, even if it covers no
    /// pixel.
    let material: TextureReference

    /// - Parameters:
    ///   - size: Of a picture, in pixels.
    ///   - pictures: How many of them have room.
    init?(_ label: String, size: SIMD2<Int>, pictures: Int, on renderer: MetalRenderer) {
        guard size.x > 0, size.y > 0 else { return nil }

        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = .rgba8Unorm
        descriptor.width = size.x
        descriptor.height = size.y
        descriptor.arrayLength = max(1, renderer.rasterSampleCount) * pictures
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        guard let texture = renderer.device.makeTexture(descriptor: descriptor) else { return nil }

        texture.label = label
        self.texture = texture
        material = .external(ExternalTextureHandle(texture: texture), colorEncoding: .linear)
    }

    /// Has the shader of a layer compiled, with the smallest memory that it can be drawn with.
    static func warmUp(_ shaderID: String, under parent: Node, on renderer: MetalRenderer) {
        guard let memory = PictureMemory("Shader warm-up", size: [1, 1], pictures: 1, on: renderer) else { return }

        ShaderWarmup.add([shaderID], to: parent, textures: [memory.material])
    }
}
