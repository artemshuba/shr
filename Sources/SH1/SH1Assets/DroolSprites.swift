import Foundation

/// The pictures of the Split Head's drool: the stains of BLD.TIM in another palette for the drops, and EF.TIM for the
/// strands.
package struct DroolSprites: Sendable {
    /// CLUT 0x53. The stains that Harry bleeds have palette 0.
    private static let palette = 1
    /// The two columns of the stains, eight rows of 32 texels.
    private static let stains = SIMD2(64, 256)
    /// The first line of the ``image`` that the strands cover. Each of the three has twelve lines.
    package static let strands = 256, strandHeight = 12
    private static let strandCount = 3

    package static let width = 128
    package static let height = Self.strands + Self.strandCount * Self.strandHeight
    /// Both files in one picture, RGBA.
    package let rgba: [UInt8]

    init(effects: Atlas, strands: Data) throws {
        let threads = try Atlas(strands)
        let width = Self.width
        guard threads.width == width, threads.height >= Self.strandCount * Self.strandHeight,
            effects.palettes > Self.palette
        else {
            throw FormatError("Unexpected EF sprites.")
        }

        var image = [UInt8](repeating: 0, count: width * Self.height * 4)
        func copy(_ atlas: Atlas, from origin: SIMD2<Int>, size: SIMD2<Int>, to line: Int) {
            let pixels = atlas.unpacked()
            for y in 0..<size.y {
                let source = ((origin.y + y) * atlas.atlasWidth + origin.x) * 4, target = (line + y) * width * 4
                image.replaceSubrange(target..<target + size.x * 4, with: pixels[source..<source + size.x * 4])
            }
        }
        copy(
            effects,
            from: [
                Self.palette % effects.columns * effects.width, Self.palette / effects.columns * effects.height,
            ], size: Self.stains, to: 0)
        copy(threads, from: .zero, size: [width, Self.strandCount * Self.strandHeight], to: Self.strands)
        rgba = image
    }
}
