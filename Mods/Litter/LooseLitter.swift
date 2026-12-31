import AtomicBase
import AtomicEnvironment
import SH1Assets
import SH1Game
import SH1Rendering
import SHCore
import simd

/// Pieces of litter that the wind can move. Without wind they lie where they are and cost no work.
///
/// The pieces are drawn in tiles of the street. A frame changes only the tiles with a piece in motion.
@MainActor final class LooseLitter {
    /// The pieces that began in the same part of the street.
    private struct Tile {
        let part: MeshComponent
        let deformer: MeshDeformer
        /// The camera and two vectors for each piece, see ``LitterDeformer``.
        var places: [SIMD4<Float>]
        /// Around every place where one of the pieces has been.
        var low = SIMD3<Float>(repeating: .infinity), high = SIMD3<Float>(repeating: -.infinity)

        mutating func set(_ index: Int, center: SIMD3<Float>?, turn: simd_quatf, reach: Float) {
            (places[1 + index * 2], places[2 + index * 2]) = LitterDeformer.parameters(center: center, turn: turn)
            guard let center else { return }

            low = simd_min(low, center - reach)
            high = simd_max(high, center + reach)
        }

        @MainActor func draw() {
            let isEmpty = low.x > high.x
            let bounds = AxisAlignedBoundingBox(
                min: isEmpty ? .zero : Vector3(low.x, low.y, low.z),
                max: isEmpty ? .zero : Vector3(high.x, high.y, high.z))
            part.mesh.deform(with: deformer, parameters: places, bounds: bounds)
        }
    }

    /// The tile of a piece and the place of the piece in it.
    private struct Slot {
        let tile, index: Int
    }

    /// Metres along each side of a tile.
    private static let tileSize: Float = 8
    /// Metres before and behind the camera within which there is wind. The fog hides what lies beyond.
    private static let reach: Float = 24, behind: Float = 3
    /// Metres from the camera where a small piece no longer shows in the fog.
    private static let fogged: Float = 20
    /// Seconds. After a longer pause between two frames the wind goes on from where it was.
    private static let longestStep = 0.1
    /// Metres that a piece may stray. Then it comes back once nobody sees it, or the street would soon be empty.
    private static let leash: Float = 12
    /// The part of the pieces that is checked for this in every frame.
    private static let shifts = 60
    /// Metres between the places that are tried when a piece comes back with the wind, and its height there.
    private static let entranceStep: Float = 2, entranceHeight: Float = 0.8
    /// The least wind in metres per second that brings a piece back.
    private static let entranceSpeed: Float = 1.6
    /// Metres per second below which a foot can move a piece again.
    private static let slow: Float = 0.3
    /// Where pieces wait that are not in the street yet.
    private static let nowhere = SIMD3<Float>(1e5, 0, 1e5)

    let node: Node
    let pieces: [LitterPiece]
    /// The origin of the rendered coordinates.
    let origin: SIMD3<Float>
    private(set) var bodies = WindBodies(seed: 1999)
    private let ground: StreetGround
    private var tiles = [Tile]()
    private var slots = [Slot]()
    /// Whether the pieces lay in the street at first and return there.
    private let isPlaced: Bool
    /// The time of the last frame.
    private var clock: Double?
    private var shift = 0
    private var feet = Footsteps()
    private var grid = LitterGrid()

    /// - Parameters:
    ///   - material: Shows the picture of `art`.
    ///   - isPlaced: Whether the pieces lie at their centers. The others stay away until ``release(_:at:velocity:turn:)``.
    init(
        _ pieces: [LitterPiece], isPlaced: Bool, art: LitterArt, material: ShaderMaterial, ground: StreetGround,
        origin: SIMD3<Float>, name: String
    ) {
        self.pieces = pieces
        self.isPlaced = isPlaced
        self.ground = ground
        self.origin = origin
        node = Node(name: name)

        var groups = [[Int]](), indices = [SIMD2<Float>: Int]()
        for (index, piece) in pieces.enumerated() {
            let center = isPlaced ? piece.center : Self.nowhere
            bodies.add(WindBody(piece.wind(weight: Self.weight(index)), at: center, isGrounded: true))
            let key = (SIMD2(center.x, center.z) / Self.tileSize).rounded(.down)
            let tile = indices[key] ?? groups.count
            if tile == groups.count {
                indices[key] = tile
                groups.append([])
            }
            grid.add(at: center)
            slots.append(Slot(tile: tile, index: groups[tile].count))
            groups[tile].append(index)
        }

        for group in groups { addTile(group.map { pieces[$0] }, art: art, material: material) }
        for index in pieces.indices { place(index) }
        for tile in tiles { tile.draw() }
    }

    /// Whether the camera cannot see a place in the coordinates of the disc.
    func isHidden(_ place: SIMD3<Float>, from view: CameraView) -> Bool {
        let way = place - origin - view.eye
        return simd_dot(way, view.forward) < -1 || simd_length(way) > Self.fogged
    }

    /// Takes a piece from wherever it is and lets it go in the air.
    func release(_ index: Int, at center: SIMD3<Float>, velocity: SIMD3<Float>, turn: simd_quatf) {
        let kind = bodies.bodies[index].kind
        bodies.replace(index, with: WindBody(kind, at: center, velocity: velocity, orientation: turn))
    }

    /// Moves the pieces to the time of a frame.
    func update(_ frame: StreetFrame) {
        let elapsed = clock.map { min(max(0, frame.time - $0), Self.longestStep) } ?? 0
        clock = frame.time
        guard elapsed > 0 else { return }

        feet.update(frame.walkers, elapsed: Float(elapsed), ground: ground.height)
        kickPieces()
        guard frame.wind != nil || !bodies.awake.isEmpty else { return }

        let eye = frame.view.eye + origin, forward = frame.view.forward
        let place = SIMD2(eye.x, eye.z), ahead = SIMD2(forward.x, forward.z)
        let before = bodies.awake
        bodies.step(
            by: Float(elapsed),
            wind: { [wind = frame.wind] point in
                let way = point - place
                guard let wind, simd_length_squared(way) < Self.reach * Self.reach,
                    simd_dot(way, ahead) > -Self.behind
                else { return .zero }

                return wind(point)
            }, ground: ground.height)
        draw(Set(before).union(bodies.awake).union(isPlaced ? returnStrays(frame) : []), eye: frame.view.eye)
    }

    /// From 0 to 1, the same for an index on every run.
    private static func weight(_ index: Int) -> Float {
        let share = Double(index) * 0.618_033_988_749_895
        return Float(share - share.rounded(.down))
    }

    private func addTile(_ pieces: [LitterPiece], art: LitterArt, material: ShaderMaterial) {
        let part = MeshComponent(mesh: Mesh(vertices: []))
        part.material = material
        part.depthBias = .decal
        part.castsShadows = false
        let node = Node(name: "Litter")
        node.addComponent(part)
        self.node.addChild(node)

        // Around the pieces themselves, so that they can turn.
        let shapes = pieces.map { LitterMesh.vertices([$0], art: art, origin: $0.center) }
        tiles.append(
            Tile(
                part: part, deformer: LitterDeformer.make(shapes),
                places: [LitterDeformer.above] + Array(repeating: .zero, count: pieces.count * 2)))
    }

    private func draw(_ moved: Set<Int>, eye: SIMD3<Float>) {
        var changed = Set<Int>()
        for index in moved {
            place(index)
            changed.insert(slots[index].tile)
        }
        for tile in changed {
            tiles[tile].places[0] = SIMD4(eye, 1)
            tiles[tile].draw()
        }
    }

    /// Lets the pieces under someone's feet fly aside.
    private func kickPieces() {
        for index in feet.touched.flatMap({ grid.pieces(around: $0) }) {
            let body = bodies.bodies[index]
            // One that a foot has just touched is on its way.
            guard body.isGrounded, simd_length(body.velocity) < Self.slow,
                let velocity = feet.kick(at: [body.position.x, body.position.z], weight: pieces[index].weight)
            else { continue }

            bodies.kick(index, velocity: velocity)
        }
    }

    /// Tells the tile of a piece where the piece is.
    private func place(_ index: Int) {
        let body = bodies.bodies[index], slot = slots[index]
        grid.move(index, to: body.position)
        // A tilted piece stands on its rim.
        let up = body.orientation.act([0, 1, 0]).y, rise = pieces[index].radius * max(0, 1 - up * up).squareRoot()
        let center = body.position == Self.nowhere ? nil : body.position - origin + [0, rise, 0]
        tiles[slot.tile].set(slot.index, center: center, turn: body.orientation, reach: pieces[index].radius * 2)
    }

    /// Brings pieces back that have blown far away, and returns them. As much comes with the wind as goes with it.
    private func returnStrays(_ frame: StreetFrame) -> [Int] {
        shift = (shift + 1) % Self.shifts
        var returned = [Int]()
        for index in stride(from: shift, to: pieces.count, by: Self.shifts) {
            let home = pieces[index].center, body = bodies.bodies[index]
            guard simd_distance(home, body.position) > Self.leash, isHidden(body.position, from: frame.view) else {
                continue
            }

            if isHidden(home, from: frame.view) {
                bodies.replace(index, with: WindBody(body.kind, at: home, isGrounded: true))
            } else if let wind = frame.wind, let place = entrance(to: home, with: wind, view: frame.view) {
                let flow = wind([place.x, place.z])
                release(index, at: place, velocity: [flow.x, 0, flow.y], turn: body.orientation)
            } else {
                continue
            }
            returned.append(index)
        }
        return returned
    }

    /// The nearest place upwind of `home` that nobody sees, if a gust passes there now.
    private func entrance(to home: SIMD3<Float>, with wind: AirFlow, view: CameraView) -> SIMD3<Float>? {
        let flow = wind([home.x, home.z])
        guard simd_length(flow) > 0 else { return nil }

        let upwind = -simd_normalize(SIMD3(flow.x, 0, flow.y))
        let way = stride(from: Self.entranceStep, through: 2 * Self.reach, by: Self.entranceStep).lazy
            .map { home + upwind * $0 }.first { self.isHidden($0, from: view) }
        guard let way, simd_length(wind([way.x, way.z])) > Self.entranceSpeed,
            let height = ground.height(at: [way.x, way.z])
        else { return nil }

        return [way.x, height + Self.entranceHeight, way.z]
    }
}
