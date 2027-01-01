extension Atlas {
    /// Bytes of a texel.
    private static let texelSize = 4

    /// The pixels for a smoothing filter. The texels of a hole are black on the disc, which the console never shows.
    /// A filter mixes them into the edge of the picture as a dark line, so here they take the color of what is beside
    /// them. They stay transparent.
    package var smoothPixels: [UInt8] {
        let stride = atlasWidth * Self.texelSize
        let source = unpacked()
        var pixels = source
        source.withUnsafeBufferPointer { source in
            pixels.withUnsafeMutableBufferPointer { target in
                for y in 0..<atlasHeight {
                    for x in 0..<atlasWidth where source[y * stride + x * Self.texelSize + 3] == 0 {
                        guard let color = edgeColor(source, x: x, y: y) else { continue }

                        let first = y * stride + x * Self.texelSize
                        for channel in 0..<3 { target[first + channel] = color[channel] }
                    }
                }
            }
        }
        return pixels
    }

    /// The mean of the visible texels around a hole, in the same palette. Nil if there are none.
    private func edgeColor(_ source: UnsafeBufferPointer<UInt8>, x: Int, y: Int) -> SIMD3<UInt8>? {
        let left = x / width * width, top = y / height * height
        var sum = SIMD3<Int>.zero, count = 0
        for row in max(top, y - 1)...min(top + height - 1, y + 1) {
            for column in max(left, x - 1)...min(left + width - 1, x + 1) {
                let texel = (row * atlasWidth + column) * Self.texelSize
                guard source[texel + 3] != 0 else { continue }

                sum = sum &+ SIMD3(Int(source[texel]), Int(source[texel + 1]), Int(source[texel + 2]))
                count += 1
            }
        }
        guard count > 0 else { return nil }

        return SIMD3<UInt8>(truncatingIfNeeded: sum / count)
    }
}
