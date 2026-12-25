/// The snowflake of Particle_SnowDraw, which is a triangle over a few texels of BG_ETC.TIM. Only the texels below are
/// left of it, the others are transparent.
struct FlakeSprite {
    /// One pixel of the original's picture.
    struct Texel: Equatable {
        /// From the left and from the top.
        let column, row: Int
        /// The 5-bit color.
        let level: Float
    }

    /// The first sprite reaches this far, in metres.
    static let nearLimit: Float = 2
    /// From here on a flake is a single pixel.
    static let farLimit: Float = 8
    /// The brightest 5-bit color.
    static let white: Float = 31

    /// A cross. Both colors of its palette, row 96, are the same.
    private static let near: Float = 27
    /// The corner and the rest of the small square, from palette rows 98 to 103, one for each metre from 2 m on.
    private static let square: [(corner: Float, rest: Float)] = [
        (27, 20), (23, 13), (20, 8), (18, 5), (17, 4), (16, 3),
    ]
    /// Palette row 103.
    private static let far: Float = 16

    /// The pixels along one side.
    let side: Int
    let texels: [Texel]

    /// - Parameter depth: In front of the camera, in metres.
    init(depth: Float) {
        if depth < Self.nearLimit {
            side = 3
            texels = [(1, 0), (0, 1), (1, 1), (2, 1), (1, 2)].map { Texel(column: $0.0, row: $0.1, level: Self.near) }
        } else if depth < Self.farLimit {
            let levels = Self.square[Int(depth - Self.nearLimit)]
            side = 2
            texels = [(0, 0), (1, 0), (0, 1), (1, 1)].map { column, row in
                Texel(column: column, row: row, level: column + row == 0 ? levels.corner : levels.rest)
            }
        } else {
            side = 1
            texels = [Texel(column: 0, row: 0, level: Self.far)]
        }
    }

    var brightest: Float { texels.map(\.level).max() ?? 0 }
    /// How many pixels of the brightest color give as much light as all of them.
    var area: Float { texels.map(\.level).reduce(0, +) / brightest }
}
