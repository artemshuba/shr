import AtomicBase
import SH1Assets
import SH1TestSupport
import Testing

@testable import SH1Rendering

/// The renderer drops the pixels of a map that the GPU has. Another renderer needs them again.
@Test(.needsDisc, arguments: [false, true]) func droppedPixelsComeBack(isSmooth: Bool) throws {
    let atlas = try #require(TestDisc.map(.cafe).batches.first).atlas
    let image = TextureAsset(atlas, isSmooth: isSmooth), pixels = image.bytes
    #expect(pixels == (isSmooth ? atlas.smoothPixels : atlas.unpacked()))

    image.releaseBytesIfReloadable()
    #expect(!image.areBytesResident)
    #expect(image.bytes == pixels)
}
