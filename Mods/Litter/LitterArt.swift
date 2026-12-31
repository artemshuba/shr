import AtomicBase
import SH1Rendering
import simd

/// The atlas of the litter: leaves drawn for the port, and paper from the disc.
///
/// The leaves come first, one column per shape and one row per color, then the papers.
struct LitterArt {
    /// A part of the atlas in texture coordinates.
    struct Area {
        let origin, size: SIMD2<Float>
        /// Half the sides on the ground, relative to the longer one.
        let shape: SIMD2<Float>
    }

    /// The colors of the leaves.
    static let tints = leafTints.count
    /// The colors of fresh leaves and of withered ones.
    static let greens = 0..<3, browns = 3..<tints

    /// In texels. A leaf is as fine as the grain of the asphalt around it.
    private static let tile = 64
    private static let width = 512
    private static let leafRows = tile * tints
    /// Keeps the filter from reaching into the next picture.
    private static let margin = 2
    /// Fallen this summer, in the green of the game's crowns, and then long ago. All stay close to the road in
    /// brightness, or they would look pasted on.
    private static let leafTints: [SIMD3<Float>] = [
        [0.195, 0.235, 0.14], [0.15, 0.185, 0.12], [0.27, 0.27, 0.155],
        [0.34, 0.27, 0.16], [0.30, 0.22, 0.15], [0.22, 0.165, 0.125],
    ]
    private static let twigTint = SIMD3<Float>(0.24, 0.19, 0.15)
    /// The dark spots on a rotting leaf.
    private static let rot = SIMD3<Float>(0.11, 0.09, 0.08)
    /// The mean brightness of wet paper on the ground. The disc shows its papers under a lamp.
    private static let paperLight: Float = 0.28
    /// How much of the lamp's yellow stays.
    private static let paperColor: Float = 0.25

    let image: TextureAsset
    let newspapers, notes: [Area]
    private let leaves: [[Area]]

    init(papers: [PaperPicture]) {
        var canvas = Canvas(
            width: Self.width,
            height: Self.leafRows + (papers.map(\.height).max() ?? 0) + 2 * Self.margin)
        Self.drawLeaves(on: &canvas)

        var newspapers = [Area](), notes = [Area](), x = Self.margin
        for paper in papers where x + paper.width + Self.margin <= Self.width {
            let y = Self.leafRows + Self.margin
            Self.draw(paper, atX: x, y: y, on: &canvas)
            let area = canvas.area(x: x, y: y, width: paper.width, height: paper.height, inset: 0)
            switch paper.kind {
            case .newspaper: newspapers.append(area)
            case .note: notes.append(area)
            }
            x += paper.width + 2 * Self.margin
        }
        self.newspapers = newspapers
        self.notes = notes
        image = TextureAsset(width: canvas.width, height: canvas.height, bytes: canvas.pixels)
        leaves = LitterLeaf.allCases.map { leaf in
            (0..<Self.tints).map {
                canvas.area(
                    x: leaf.rawValue * Self.tile, y: $0 * Self.tile, width: Self.tile, height: Self.tile, inset: 1)
            }
        }
    }

    func area(_ leaf: LitterLeaf, tint: Int) -> Area { leaves[leaf.rawValue][tint] }

    private static func drawLeaves(on canvas: inout Canvas) {
        for leaf in LitterLeaf.allCases {
            for y in 0..<leafRows {
                for x in 0..<tile {
                    let texel = SIMD2(Float(x), Float(y % tile)) + 0.5
                    let p = (texel / Float(tile) * 2 - 1) * SIMD2(1, -1)
                    let shade = leaf.shade(at: p)
                    let seed = UInt32(leaf.rawValue * tints + y / tile)
                    let grain = 0.8 + 0.4 * StreetPatches.noise(texel / 1.5, seed: seed + 71)
                    let spots = simd_smoothstep(0.58, 0.8, StreetPatches.noise(texel / 6, seed: seed + 101))
                    let tint =
                        leaf == .twig ? twigTint : simd_mix(leafTints[y / tile], rot, .init(repeating: spots * 0.7))
                    // A clear texel keeps the color, so that filtering does not darken the outline.
                    canvas.set(leaf.rawValue * tile + x, y, tint * (shade ?? 0.7) * grain, opaque: shade != nil)
                }
            }
        }
    }

    private static func draw(_ paper: PaperPicture, atX left: Int, y top: Int, on canvas: inout Canvas) {
        let texels = (0..<paper.width * paper.height).map { index in
            let i = index * 4
            let color = SIMD3(Float(paper.rgba[i]), Float(paper.rgba[i + 1]), Float(paper.rgba[i + 2])) / 255
            return (color: color, opaque: paper.rgba[i + 3] != 0)
        }
        func light(_ color: SIMD3<Float>) -> Float { simd_dot(color, [0.3, 0.59, 0.11]) }
        let sheet = texels.filter(\.opaque)
        let gain = paperLight * Float(sheet.count) / max(sheet.reduce(0) { $0 + light($1.color) }, 1e-3)

        for (index, texel) in texels.enumerated() {
            let gray = SIMD3(repeating: light(texel.color))
            let color =
                texel.opaque
                ? simd_mix(gray, texel.color, .init(repeating: paperColor)) * gain : .init(repeating: paperLight)
            canvas.set(left + index % paper.width, top + index / paper.width, color, opaque: texel.opaque)
        }
    }

    private struct Canvas {
        let width, height: Int
        var pixels: [UInt8]

        init(width: Int, height: Int) {
            self.width = width
            self.height = height
            pixels = Array(repeating: 0, count: width * height * 4)
        }

        func area(x: Int, y: Int, width: Int, height: Int, inset: Float) -> Area {
            let atlas = SIMD2(Float(self.width), Float(self.height)), size = SIMD2(Float(width), Float(height))
            return Area(
                origin: (SIMD2(Float(x), Float(y)) + inset) / atlas, size: (size - 2 * inset) / atlas,
                shape: size / size.max())
        }

        mutating func set(_ x: Int, _ y: Int, _ color: SIMD3<Float>, opaque: Bool) {
            let value = simd_clamp(color, .zero, .one) * 255, i = (y * width + x) * 4
            pixels[i] = UInt8(value.x)
            pixels[i + 1] = UInt8(value.y)
            pixels[i + 2] = UInt8(value.z)
            pixels[i + 3] = opaque ? 255 : 0
        }
    }
}
