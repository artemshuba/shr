import AtomicBase
import SH1Assets

extension TextureAsset {
    /// The image with all palettes of an atlas.
    ///
    /// The renderer drops the pixels once the GPU has them. The atlas can unpack them again.
    ///
    /// - Parameter isSmooth: Whether a filter will mix neighboring texels, see ``SH1Assets/Atlas/smoothPixels``.
    init(_ atlas: Atlas, isSmooth: Bool = false) {
        let read: @Sendable () -> [UInt8] = { isSmooth ? atlas.smoothPixels : atlas.unpacked() }
        self.init(width: atlas.atlasWidth, height: atlas.atlasHeight, bytes: read())
        makeReloadable(read)
    }
}
