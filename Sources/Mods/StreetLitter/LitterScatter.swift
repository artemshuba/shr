import Foundation
import SH1Assets
import SH1Rendering
import simd

/// Decides where leaves and paper have gathered. Leaves fall below the trees, and the wind carries them on until a curb
/// or a wall stops them.
/// The same street always gets the same litter.
struct LitterScatter {
    enum Kind: Hashable {
        case leaf(LitterLeaf), note, newspaper
    }

    struct Piece {
        /// In metres in the coordinates of the disc.
        let center: SIMD3<Float>
        let kind: Kind
        /// Chooses the color of a leaf or the picture of a paper.
        let variant: Int
        /// Half the longer side in metres, and the direction in radians.
        let radius, yaw: Float
        /// How far the halves of a leaf rise from the ground, as a slope. For paper, how high its wrinkles are in
        /// metres.
        let fold: Float
    }

    /// Pieces in a cell of ``StreetGround``.
    private enum Density {
        /// Right below a tree.
        static let tree: Float = 0.75
        /// At the foot of a curb and in front of it, beside a wall and in the open, far from any tree.
        static let curb: Float = 0.85, gutter: Float = 0.13, wall: Float = 0.12, open: Float = 0.006
        /// How much more there is where the wind comes from a tree.
        static let drift: Float = 5
    }

    /// In metres. Leaves fall a little beyond the crown, and the wind carries some much farther.
    private static let treeReach: Float = 2.8, windReach: Float = 6
    /// In metres. Leaves lie thickest in the corner below the curb and thin out into the road.
    private static let curbWidth: Float = 0.16, gutterWidth: Float = 0.5
    /// The share of newspapers, and of all papers, among the pieces where paper gathers.
    private static let newspapers: Float = 0.012, papers: Float = 0.036
    /// In metres. A paper nearer to the curb would stick into it.
    private static let paperRoom: Float = 0.2
    /// The share of leaves that are still green, below a tree and far from one. The street is in summer.
    private static let greenBelowTree: Float = 0.75, greenElsewhere: Float = 0.5
    /// In metres. Billboards nearer than this belong to one crown.
    private static let crownWidth: Float = 3
    /// The size of the clusters in metres, and the noise at which one begins and is full.
    static let clusterSize: Float = 1.9
    static let clusterSeed: UInt32 = 7
    private static let cluster: SIMD2<Float> = [0.25, 0.80]
    /// How the clusters vary the density. No place is swept clean.
    private static let unevenness: SIMD2<Float> = [0.65, 1.45]
    /// In metres. A piece farther from the ground hangs in the air or lies buried.
    private static let groundReach: Float = 0.05

    private(set) var pieces = [Piece]()
    private let trees: [SIMD2<Float>]
    private var random = Random()

    init(_ batches: [MapScene.Batch], foliage: MapScene.Foliage?, gutters: StreetGutters) {
        trees = Self.trunks(foliage)
        let ground = StreetGround(batches)
        for row in 0..<ground.rows {
            for column in 0..<ground.columns { fill(column, row, of: ground, gutters: gutters) }
        }

        // The cells of the grid are coarser than the edges of the street.
        let street = StreetRay(batches)
        pieces.removeAll { !Self.lies($0, on: street) }
    }

    private static func lies(_ piece: Piece, on street: StreetRay) -> Bool {
        let reach = SIMD3<Float>(0, groundReach, 0)
        return street.first(from: piece.center + reach, along: -2 * reach) != nil
    }

    /// Every crown is a cluster of billboards around its trunk.
    private static func trunks(_ foliage: MapScene.Foliage?) -> [SIMD2<Float>] {
        var crowns = [(sum: SIMD2<Float>, count: Float)]()
        for sprite in foliage?.sprites ?? [] {
            let point = SIMD2(sprite.center.x, sprite.center.z)
            if let index = crowns.firstIndex(where: { simd_distance($0.sum / $0.count, point) < crownWidth }) {
                crowns[index].sum += point
                crowns[index].count += 1
            } else {
                crowns.append((point, 1))
            }
        }
        return crowns.map { $0.sum / $0.count }
    }

    private mutating func fill(_ column: Int, _ row: Int, of ground: StreetGround, gutters: StreetGutters) {
        guard let height = ground.height(column, row) else { return }
        let point = ground.center(column, row), trunk = distanceToTree(point)
        let below = exp(-trunk * trunk / (Self.treeReach * Self.treeReach))
        let wind = 1 + Density.drift * exp(-trunk / Self.windReach)

        let curb = gutters.distance(at: [point.x, height, point.y])
        let wall = curb == nil && ground.endsBeside(column, row)
        var caught = Density.open
        if let curb {
            caught += Density.curb * exp(-curb / Self.curbWidth) + Density.gutter * exp(-curb / Self.gutterWidth)
        } else if wall {
            caught += Density.wall
        }

        let noise = StreetPatches.noise(point / Self.clusterSize, seed: Self.clusterSeed)
        let gathered = simd_smoothstep(Self.cluster.x, Self.cluster.y, noise)
        let amount = simd_mix(Self.unevenness.x, Self.unevenness.y, gathered)
        var expected = (below * Density.tree + caught * wind) * amount
        while random.next() < expected {
            expected -= 1
            let jitter = SIMD2(random.next(), random.next()) - 0.5
            let place = point + jitter * StreetGround.cell
            add(at: [place.x, height, place.y], tree: below, takesPaper: curb.map { $0 > Self.paperRoom } ?? wall)
        }
    }

    private func distanceToTree(_ point: SIMD2<Float>) -> Float {
        var nearest = Float.infinity
        for tree in trees { nearest = min(nearest, simd_distance_squared(tree, point)) }
        return sqrt(nearest)
    }

    private mutating func add(at center: SIMD3<Float>, tree: Float, takesPaper: Bool) {
        let choice = random.next()
        let kind: Kind
        let radius, fold: Float
        switch choice {
        case ..<Self.newspapers where takesPaper:
            // A folded newspaper is about 40 cm long and lies almost flat.
            kind = .newspaper
            radius = 0.2
            fold = 0.006
        case ..<Self.papers where takesPaper:
            kind = .note
            radius = 0.09 + 0.05 * random.next()
            fold = 0.02 + 0.02 * random.next()
        case ..<(0.05 + 0.05 * tree):
            kind = .leaf(.twig)
            radius = 0.09 + 0.08 * random.next()
            fold = 0.03
        default:
            kind = .leaf([.maple, .beech, .curled][min(2, Int(random.next() * 3))])
            radius = 0.055 + 0.035 * random.next()
            fold = 0.1 + 0.4 * random.next()
        }
        let isGreen = random.next() < simd_mix(Self.greenElsewhere, Self.greenBelowTree, tree)
        let tints = isGreen ? LitterArt.greens : LitterArt.browns
        let variant = tints.lowerBound + Int(random.next() * Float(tints.count))
        pieces.append(
            Piece(
                center: center, kind: kind, variant: variant, radius: radius,
                yaw: random.next() * 2 * .pi, fold: fold))
    }

    /// SplitMix64, from 0 to 1.
    private struct Random {
        private var state: UInt64 = 1999

        mutating func next() -> Float {
            state &+= 0x9e37_79b9_7f4a_7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
            z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
            return Float((z ^ (z >> 31)) >> 40) / Float(1 << 24)
        }
    }
}
