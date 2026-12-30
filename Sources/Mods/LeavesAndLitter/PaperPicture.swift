import SH1Assets

/// A picture of paper from the disc: a newspaper or a crumpled note.
struct PaperPicture {
    enum Kind {
        case newspaper, note
    }

    let kind: Kind
    let width, height: Int
    /// RGBA. Clear outside the paper.
    let rgba: [UInt8]

    /// - Parameters:
    ///   - origin: Where the picture was cut from its page, in texels.
    ///   - outline: The corners of the paper in texels of the page, for a picture with a background.
    private init(_ kind: Kind, _ picture: DiscPicture, origin: SIMD2<Int>, outline: [SIMD2<Float>]) {
        var pixels = picture.rgba
        for index in 0..<picture.width * picture.height {
            let texel = SIMD2(index % picture.width, index / picture.width) &+ origin
            let isPaper = Self.contains([Float(texel.x) + 0.5, Float(texel.y) + 0.5], in: outline)
            if !isPaper { pixels[index * 4 + 3] = 0 }
        }
        self.kind = kind
        width = picture.width
        height = picture.height
        rgba = pixels
    }

    /// The two newspapers that Harry can read, and the blank side of a note pinned up on Levin Street.
    static func all(in disc: Library) throws -> [PaperPicture] {
        func paper(
            _ kind: Kind, _ path: String, palette: Int = 0, origin: SIMD2<Int>, size: SIMD2<Int>,
            outline: [SIMD2<Float>] = []
        ) throws -> PaperPicture {
            let picture = try disc.picture(path, palette: palette, origin: origin, size: size)
            return PaperPicture(kind, picture, origin: origin, outline: outline)
        }

        return [
            try paper(.newspaper, "TIM/NEWSP1.TIM", origin: [78, 16], size: [174, 208]),
            // This one lies on a dark table beside a magazine.
            try paper(
                .newspaper, "TIM/NEWSP2.TIM", origin: [48, 24], size: [176, 176],
                outline: [[49, 48], [71, 39], [190, 27], [220, 181], [103, 195], [63, 198], [49, 180]]),
            try paper(.note, "BG/THR0702H.TIM", palette: 3, origin: [0, 192], size: [128, 64]),
        ]
    }

    /// Whether a convex outline contains a point. An empty one contains everything.
    private static func contains(_ point: SIMD2<Float>, in outline: [SIMD2<Float>]) -> Bool {
        outline.indices.allSatisfy { index in
            let a = outline[index], b = outline[(index + 1) % outline.count] - a, p = point - a
            return b.x * p.y - b.y * p.x >= 0
        }
    }
}
