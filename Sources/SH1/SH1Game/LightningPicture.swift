import SH1Assets
import simd

/// What there is to see of the lightning of a boss and of the wave that throws Harry back, or of the fire that falls as
/// it dies. World space
package struct LightningPicture: Sendable {
    /// One piece of a bolt between two of its joints, func_800DBD94.
    package struct Piece: Sendable {
        /// The left and the right corner at its start, then those at its end.
        package let corners: [SIMD3<Float>]
        /// Which half of the picture it shows.
        package let isOdd: Bool
        /// 8 bits
        package let light: Int
    }

    package struct Spark: Sendable {
        /// How the picture lies in the world.
        package enum Plane: Sendable {
            /// Flat on the screen, func_800D8954.
            case screen
            /// Upright around its place. It turns to the camera and rolls to its way, func_800D8D90.
            case upright
        }

        package let position: SIMD3<Float>
        package let frame: LightningSprite.Frame
        /// Metres for 256 texels.
        package let size: Float
        /// 8 bits
        package let light: Int
        package let plane: Plane
    }

    /// A flame on the ground.
    package struct Flame: Sendable {
        package let position: SIMD3<Float>
        /// 8 bits
        package let light: Int
    }

    /// Light on a coarse grid over the screen.
    package struct Wave: Sendable {
        package enum Look: Sendable {
            /// The ring that throws Harry back, func_800DF418.
            case ring
            /// Embers that fly apart, func_800D77E4. The upper rows are farther away than the lower ones.
            case embers
        }

        package let look: Look
        /// The light at each corner of the grid, row by row. 8 bits
        package let grid: [UInt8]
        package let columns, rows: Int
        /// The first corner from the middle of the screen, and the distance between two of them. Pixels
        package let corner: SIMD2<Int>, cell: Int
        /// The wave hides behind what is closer than this.
        package let place: SIMD3<Float>
    }

    /// The star that shines far away, func_800D87D4.
    package struct Star: Sendable {
        package let position: SIMD3<Float>
        /// How far its longest spikes have turned, 4096 units a turn.
        package let angle: Int
    }

    /// How far a picture that stands upright leans from the vertical, in radians.
    package static let roll = Float(FallingFires.roll) * .pi / 2048
    private static let quarterTurn = 1024

    package let pieces: [Piece]
    /// The palette of the pieces and the sparks.
    package let palette: Int
    package let sparks: [Spark]
    package let wave: Wave?
    package let flames: [Flame]
    package let stars: [Star]

    init(_ lightning: Lightning, palette: Int, wave: ShockWave? = nil) {
        self.palette = palette
        pieces = lightning.bolts.compactMap { $0 }.flatMap(Self.pieces)
        sparks = lightning.pictures.map {
            Spark(
                position: CombatSpace.world($0.position), frame: $0.frame, size: Float($0.size) / 4096,
                light: $0.light, plane: .screen)
        }
        flames = []
        stars = []
        self.wave = wave.flatMap { wave in
            guard wave.isVisible else { return nil }

            return Wave(.ring, grid: wave.grid, corner: ShockWave.corner, place: wave.place)
        }
    }

    init(_ fires: FallingFires) {
        pieces = []
        palette = 0
        sparks = fires.pictures.map {
            Spark(
                position: CombatSpace.world($0.position), frame: $0.frame, size: Float($0.size) / 4096,
                light: $0.light, plane: $0.rolls ? .upright : .screen)
        }
        wave = fires.embers.map { Wave(.embers, grid: $0.grid, corner: Embers.corner, place: $0.place) }
        stars = fires.stars.map { Star(position: CombatSpace.world($0.place &<< 4), angle: $0.angle) }
        flames = fires.living.filter { $0.kind == .flame }.map {
            Flame(position: CombatSpace.world($0.position), light: $0.light)
        }
    }

    private static func pieces(of bolt: LightningBolt) -> [Piece] {
        bolt.shown.compactMap { index in
            let segment = bolt.segments[index]
            guard segment.light > 0 else { return nil }

            let start = bolt.ends(of: index - 1), end = bolt.ends(of: index)
            // The picture does not twist by more than a quarter turn.
            let turn = GroanerMovement.signed(segment.roll - bolt.segments[index - 1].roll)
            let isStraight = abs(turn) < quarterTurn
            let corners = [isStraight ? start.0 : start.1, isStraight ? start.1 : start.0, end.0, end.1]
            return Piece(
                corners: corners.map { CombatSpace.world($0 &<< 4) }, isOdd: index % 2 == 1, light: segment.light)
        }
    }
}

extension LightningPicture.Wave {
    /// - Parameter place: Native Q8.
    fileprivate init(_ look: Look, grid: LightGrid, corner: SIMD2<Int>, place: SIMD3<Int>) {
        self.look = look
        self.grid = grid.levels
        columns = LightGrid.columns
        rows = grid.rows
        self.corner = corner
        cell = LightGrid.cell
        self.place = CombatSpace.world(place &<< 4)
    }
}
