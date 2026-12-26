import SH1Assets
import simd

/// What there is to see of the lightning of a boss and of the wave that throws Harry back, or of the fire that falls as
/// it dies. A scene of the story has more light to show. World space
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
            ///
            /// - Parameter lean: How far it leans from the vertical, in radians.
            case upright(lean: Float)
        }

        package let position: SIMD3<Float>
        package let frame: LightningSprite.Frame
        /// Metres for 256 texels.
        package let size: Float
        /// 8 bits
        package let light: Int
        /// The palette of its sheet, one for each boss.
        package let palette: Int
        package let plane: Plane
    }

    /// A flame on the ground.
    package struct Flame: Sendable {
        /// Tells the flames apart that burn at the same time.
        package let slot: Int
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
            /// The light that goes from Dahlia to Cybil, func_800D625C.
            case beam
            /// What splashes out of the bottle, func_800D6C0C.
            case splash
        }

        /// What its first corner is counted from.
        package enum Origin: Sendable {
            /// The middle of the screen.
            case screen
            /// The place on the screen.
            case place
            /// The middle of the picture that the console makes, which shows the world higher than it is.
            case console
        }

        package let look: Look
        package let origin: Origin
        /// The light at each corner of the grid, row by row. 8 bits
        package let grid: [UInt8]
        package let columns, rows: Int
        /// The first corner from the origin, and the distance between two of them. Pixels, those of the console if the
        /// corner is counted in its picture
        package let corner, cell: SIMD2<Float>
        /// The wave hides behind what is closer than this.
        package let place: SIMD3<Float>
    }

    /// The star that shines far away, func_800D87D4.
    package struct Star: Sendable {
        package let position: SIMD3<Float>
        /// How far its longest spikes have turned, 4096 units a turn.
        package let angle: Int
    }

    private static let quarterTurn = 1024

    package let pieces: [Piece]
    /// The palette of the pieces.
    package let palette: Int
    package let sparks: [Spark]
    package let waves: [Wave]
    package let flames: [Flame]
    package let stars: [Star]

    init(_ lightning: Lightning, palette: Int, wave: ShockWave? = nil) {
        self.palette = palette
        pieces = lightning.bolts.compactMap { $0 }.flatMap { Self.pieces(of: $0, from: 0) }
        sparks = lightning.pictures.map {
            Spark(
                position: CombatSpace.world($0.position), frame: $0.frame, size: Float($0.size) / 4096,
                light: $0.light, palette: palette, plane: .screen)
        }
        flames = []
        stars = []
        waves = [wave].compactMap { wave in
            guard let wave, wave.isVisible else { return nil }

            return Wave(.ring, grid: wave.grid, corner: ShockWave.corner, place: wave.place)
        }
    }

    init(_ fires: FallingFires) {
        pieces = []
        palette = 0
        sparks = fires.pictures.map {
            Spark(
                position: CombatSpace.world($0.position), frame: $0.frame, size: Float($0.size) / 4096,
                light: $0.light, palette: 0,
                plane: $0.rolls ? .upright(lean: Self.radians(FallingFires.roll)) : .screen)
        }
        waves = [fires.embers].compactMap { $0 }.map {
            Wave(.embers, grid: $0.grid, corner: Embers.corner, place: $0.place)
        }
        stars = fires.stars.map { Star(position: CombatSpace.world($0.place &<< 4), angle: $0.angle) }
        flames = fires.burning.map {
            Flame(slot: $0.slot, position: CombatSpace.world($0.fire.position), light: $0.fire.light)
        }
    }

    /// What the functions of the last room draw. Nil if there is nothing.
    init?(_ effects: MapEffects) {
        guard !effects.pictures.isEmpty || !effects.bolts.isEmpty || !effects.grids.isEmpty || !effects.stars.isEmpty
        else { return nil }

        pieces = effects.bolts.flatMap { Self.pieces(of: LightningBolt($0), from: $0.tail) }
        palette = effects.boltPalette
        sparks = effects.pictures.map {
            Spark(
                position: CombatSpace.world($0.position), frame: $0.frame, size: Float($0.size) / 4096,
                light: $0.light, palette: $0.palette,
                plane: $0.lean.map { .upright(lean: Self.radians($0)) } ?? .screen)
        }
        waves = effects.grids.map { Wave($0) }
        stars = effects.stars.map { Star(position: CombatSpace.world($0.place &<< 4), angle: $0.angle) }
        flames = effects.pictures.filter(\.isGroundFire).map {
            Flame(slot: $0.slot, position: CombatSpace.world($0.position), light: $0.light)
        }
    }

    private static func radians(_ units: Int) -> Float { Float(units) * .pi / 2048 }

    /// - Parameter first: The number of its first segment.
    private static func pieces(of bolt: LightningBolt, from first: Int) -> [Piece] {
        bolt.shown.compactMap { index in
            let segment = bolt.segments[index]
            guard segment.light > 0 else { return nil }

            let start = bolt.ends(of: index - 1), end = bolt.ends(of: index)
            // The picture does not twist by more than a quarter turn.
            let turn = GroanerMovement.signed(segment.roll - bolt.segments[index - 1].roll)
            let isStraight = abs(turn) < quarterTurn
            let corners = [isStraight ? start.0 : start.1, isStraight ? start.1 : start.0, end.0, end.1]
            return Piece(
                corners: corners.map { CombatSpace.world($0 &<< 4) }, isOdd: (first + index) % 2 == 1,
                light: segment.light)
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
        self.corner = SIMD2<Float>(corner)
        cell = SIMD2(repeating: Float(LightGrid.cell))
        origin = .screen
        self.place = CombatSpace.world(place &<< 4)
    }

    /// The pixels of the console are lower than wide.
    fileprivate init(_ grid: MapEffects.Grid) {
        let pixel = SIMD2<Float>(1, 1 / ProgramView.stretch)
        origin = grid.followsPlace ? .place : .console
        look =
            switch grid.look {
            case .embers: .embers
            case .beam: .beam
            case .splash: .splash
            }
        self.grid = grid.levels
        columns = grid.columns
        rows = grid.rows
        corner = SIMD2<Float>(grid.corner) * (grid.followsPlace ? pixel : .one)
        cell = Float(grid.cell) * pixel
        place = CombatSpace.world(grid.place &<< 4)
    }
}
