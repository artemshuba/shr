import AtomicBase
import Metal
import SH1Assets
import SH1Game
import SHCore
import simd

/// The acid of the Twinfeeler and what it does to the floor: scratches, holes, dirt and dust.
///
/// Most of its pictures take light from what is behind them and then add some. The shader reads the picture so far, and
/// the mesh puts the packets in the order of the original's table: the floor first, then the rest from the back.
@MainActor
final class TwinfeelerMesh {
    static let id = "shr.map4_s03.marks"

    /// What a packet does to the picture behind it. The shader has the same numbers.
    private enum Kind: Float { case plain, adds, takes }

    /// Something in the air, which is drawn in the order of its distance.
    private struct Puff {
        let depth: Float
        let vertices: [Vertex]
    }

    private static let triangles = [0, 1, 2, 2, 1, 3]
    /// The picture of the original is this many lines high.
    private static let logicalLines: Float = 256
    /// Keeps a mark above the floor, metres.
    private static let lift: Float = 0.003
    /// Half of a scratch, a whole hole and whole dirt, metres.
    private static let scratchRadius: Float = 0.5, holeRadius: Float = 1, dirtRadius: Float = 204.0 / 256
    /// The brightest that a mark gets, in 1/128.
    private static let markLimit = 255
    /// The size of a cell of the dust, metres. The original adds a pixel to both.
    private static let dustCell = SIMD2<Float>(8, 12) / 256
    private static let dustColumns = 11, dustLines = 9, dustCenter: Float = 5
    /// How much closer than the floor under it dust stays.
    private static let floorMargin: Float = 0.98
    /// How much closer than they are the drops go into the ordering table, metres.
    private static let streamPull: Float = 0.125, harryPull: Float = 0.5, wallPull: Float = 0.0625

    /// Where the picture is taken from, and its light.
    struct Shot {
        /// In the renderer's space.
        let view: CameraView
        /// The renderer's origin on the map.
        let origin: SIMD3<Float>
        let fov: Float
        let lamp: MapLamp
        /// What the brightness screen has added to every pixel, 0 to 1.
        let brightness: Float
    }

    private let node = Node(name: "Twinfeeler marks")
    private let part: MeshComponent
    private let material: ShaderMaterial
    private let dust: [SIMD3<Float>]

    init(parent: Node, assets: TwinfeelerAssets) {
        dust = assets.dust.map { SIMD3<Float>($0) / 255 }
        part = MeshComponent(mesh: Mesh(vertices: []))
        part.castsShadows = false
        let side = TwinfeelerSprites.side
        let image = TextureAsset(width: side, height: side, bytes: assets.sprites.rgba)
        material = ShaderMaterial(
            shaderID: Self.id, textures: [.generated(image, colorEncoding: .linear)],
            fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        part.material = material
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
        ShaderWarmup.add([Self.id], to: parent)
    }

    static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let source = try OpeningFog.source(
            header: header + "\n" + CombatPalette.kernel + CombatPalette.display, fragment: "Marks",
            shaders: SurfaceShaders())
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "larva_marks", library: library))
    }

    func update(_ effects: CombatEffects?, shot: Shot?) {
        guard let effects, let shot else {
            node.isVisible = false
            return
        }

        var vertices = [Vertex]()
        if let ground = effects.ground { appendMarks(ground, light: FloorLight(shot.lamp), shot: shot, to: &vertices) }
        for puff in puffs(effects, shot: shot).sorted(by: { $0.depth > $1.depth }) { vertices += puff.vertices }
        node.isVisible = !vertices.isEmpty
        guard node.isVisible else { return }

        material.parameters.vector0.x = shot.brightness
        part.mesh.mutateVertices { $0 = vertices }
    }

    // MARK: - Floor

    private func appendMarks(
        _ ground: TwinfeelerGround, light: FloorLight, shot: Shot, to vertices: inout [Vertex]
    ) {
        for mark in ground.scratches where mark.isVisible {
            let level = min((light.level(at: mark.point) * mark.strength) >> 12, Self.markLimit)
            let tint = light.tint * Float(level) / 128, center = mark.point - shot.origin
            let corners = (0..<4).map { index -> SIMD3<Float> in
                let x: Float = index % 2 == 0 ? -1 : 1, z: Float = index < 2 ? 1 : -1
                return center + SIMD3(x * Self.scratchRadius, Self.lift, z * Self.scratchRadius)
            }
            append(corners, picture: .scratch, tints: Array(repeating: tint, count: 4), to: &vertices)
        }

        for mark in ground.holes where mark.isVisible {
            appendGrid(
                mark, picture: .hole, across: [Self.holeRadius, 0, 0], along: [0, 0, -Self.holeRadius], light: light,
                shot: shot, to: &vertices)
        }

        // Dirt lies flat and turns to the camera.
        let right = SIMD3(shot.view.right.x, 0, shot.view.right.z)
        let across = simd_length(right) > 0 ? -simd_normalize(right) : [-1, 0, 0]
        let along = SIMD3(-across.z, 0, across.x)
        for mark in ground.dirt where mark.isVisible {
            for picture in TwinfeelerSprites.Picture.dirt {
                appendGrid(
                    mark, picture: picture, across: across * Self.dirtRadius, along: along * Self.dirtRadius,
                    light: light, shot: shot, to: &vertices)
            }
        }
    }

    /// Four quads around the middle of a mark, with the light of their corners.
    private func appendGrid(
        _ mark: GroundMark, picture: TwinfeelerSprites.Picture, across: SIMD3<Float>, along: SIMD3<Float>,
        light: FloorLight, shot: Shot, to vertices: inout [Vertex]
    ) {
        let size = Float(mark.size) / 4096
        let points = (0..<9).map { index -> SIMD3<Float> in
            let x = Float(index % 3 - 1) * size, z = Float(index / 3 - 1) * size
            return mark.point + across * x + along * z
        }
        let tints = points.map { point in
            light.tint * Float(min((light.level(at: point) * mark.strength) >> 12, Self.markLimit)) / 128
        }
        for quad in 0..<4 {
            let cell = SIMD2(quad % 2, quad / 2), first = cell.y * 3 + cell.x
            let indices = [first, first + 1, first + 3, first + 4]
            append(
                indices.map { points[$0] - shot.origin + [0, Self.lift, 0] }, picture: picture,
                cell: cell, cells: 2, tints: indices.map { tints[$0] }, to: &vertices)
        }
    }

    // MARK: - Air

    private func puffs(_ effects: CombatEffects, shot: Shot) -> [Puff] {
        let level = LampLevel(shot.lamp, environment: shot.lamp.environment)
        var puffs = [Puff]()
        if let ground = effects.ground {
            let light = FloorLight(shot.lamp)
            puffs += ground.columns.compactMap { puff(of: $0, light: light, shot: shot) }
        }
        puffs += effects.acid.compactMap { drop in
            // A quarter of the light that it takes comes back.
            puff(
                at: drop.point, radius: drop.radius, picture: drop.picture, brightness: drop.brightness, shift: 2,
                pull: Self.streamPull, shot: shot)
        }
        puffs += effects.spray.compactMap { drop in
            puff(
                at: drop.point, radius: drop.radius, picture: drop.picture,
                brightness: drop.brightness(light: level.level(at: drop.native)), shift: 1,
                pull: drop.isOnHarry ? Self.harryPull : Self.wallPull, shot: shot)
        }
        return puffs
    }

    /// - Parameter shift: The added light is this many halves of the light that it takes.
    private func puff(
        at point: SIMD3<Float>, radius: Float, picture: Int, brightness: Int, shift: Int, pull: Float, shot: Shot
    ) -> Puff? {
        let view = shot.view, ray = point - shot.origin - view.eye, depth = simd_dot(ray, view.forward)
        guard depth > pull, brightness > 0 else { return nil }

        // Closer along the ray and smaller by the same share, it looks the same.
        let share = (depth - pull) / depth, center = view.eye + ray * share
        let across = view.right * radius * share, up = view.up * radius * share
        // The pictures stand on their heads.
        let corners = [center - across - up, center + across - up, center - across + up, center + across + up]
        var vertices = [Vertex]()
        let sprite = TwinfeelerSprites.Picture.drop(picture)
        append(corners, picture: sprite, brightness: brightness, shift: shift, to: &vertices)
        return Puff(depth: depth - pull, vertices: vertices)
    }

    /// func_800D0FD4
    private func puff(of column: DustColumn, light: FloorLight, shot: Shot) -> Puff? {
        let view = shot.view, center = column.point - shot.origin
        let depth = simd_dot(center - view.eye, view.forward)
        guard column.isVisible, depth > 0 else { return nil }

        // The light counts at the height of the floor.
        let level = light.level(at: [column.point.x, 0, column.point.z])
        let intensity = (level * column.strength) >> 12
        guard intensity > 0 else { return nil }

        let pixel = depth * 2 * tan(shot.fov * .pi / 360) / Self.logicalLines
        let cell = ((Self.dustCell / pixel).rounded(.down) + 1) * pixel
        let columns = Self.dustColumns + 1
        var points = [SIMD3<Float>](), colors = [SIMD3<Float>]()
        for line in 0...Self.dustLines {
            for place in 0..<columns {
                let offset = SIMD2(Float(place) - Self.dustCenter, Float(Self.dustLines - line)) * cell
                points.append(
                    Self.overFloor(center + view.right * offset.x + view.up * offset.y, eye: view.eye, shot: shot))
                let isBorder = line == Self.dustLines || place == 0 || place == Self.dustColumns
                colors.append(isBorder ? dust[0] : color(of: column, line: line, cell: place, intensity: intensity))
            }
        }

        var vertices = [Vertex]()
        for line in 0..<Self.dustLines {
            for place in 0..<Self.dustColumns {
                let first = line * columns + place, corners = [first, first + 1, first + columns, first + columns + 1]
                guard corners.contains(where: { colors[$0] != dust[0] }) else { continue }

                append(
                    corners.map { points[$0] }, uvs: Array(repeating: .zero, count: 4),
                    tints: corners.map { colors[$0] },
                    kind: .plain, to: &vertices)
            }
        }
        return Puff(depth: depth, vertices: vertices)
    }

    /// func_800D0F40. A color flickers by up to two steps.
    private func color(of column: DustColumn, line: Int, cell: Int, intensity: Int) -> SIMD3<Float> {
        let index = (column.density(line: line, cell: cell) * intensity) >> 8
        guard index > 0 else { return dust[0] }

        var hash = UInt32(truncatingIfNeeded: column.seed &* 132 &+ line &* DustColumn.width &+ cell)
        hash = (hash ^ hash >> 15) &* 0x2c1b_3c6d
        hash = (hash ^ hash >> 12) &* 0x297a_2d39
        return dust[min(max(index + Int(hash >> 30) - 2, 0), dust.count - 1)]
    }

    /// The ordering table of the original draws dust over the floor that it sinks into.
    private static func overFloor(_ point: SIMD3<Float>, eye: SIMD3<Float>, shot: Shot) -> SIMD3<Float> {
        let ray = point - eye, floor = -shot.origin.y - eye.y
        guard floor < 0, ray.y < 0 else { return point }

        return eye + ray * min(floor / ray.y * floorMargin, 1)
    }

    // MARK: - Packets

    /// Both passes of a picture on a mark. The one that takes light comes first.
    /// - Parameters:
    ///   - cell: Which part of the picture.
    ///   - cells: How many parts it has along each side.
    private func append(
        _ corners: [SIMD3<Float>], picture: TwinfeelerSprites.Picture, cell: SIMD2<Int> = .zero, cells: Int = 1,
        tints: [SIMD3<Float>], to vertices: inout [Vertex]
    ) {
        append(
            corners, uvs: Self.uvs(picture, at: picture.taking, cell: cell, cells: cells), tints: tints, kind: .takes,
            to: &vertices)
        guard let adding = picture.adding else { return }

        append(
            corners, uvs: Self.uvs(picture, at: adding, cell: cell, cells: cells), tints: tints, kind: .adds,
            to: &vertices)
    }

    /// The same for a drop, which adds less than it takes.
    private func append(
        _ corners: [SIMD3<Float>], picture: TwinfeelerSprites.Picture, brightness: Int, shift: Int,
        to vertices: inout [Vertex]
    ) {
        let passes =
            [(picture.taking, brightness, Kind.takes)]
            + [picture.adding].compactMap { origin in
                origin.map { ($0, brightness >> shift, Kind.adds) }
            }
        for (origin, level, kind) in passes {
            append(
                corners, uvs: Self.uvs(picture, at: origin, cell: .zero, cells: 1),
                tints: Array(repeating: SIMD3(repeating: Float(level) / 128), count: 4), kind: kind, to: &vertices)
        }
    }

    private static func uvs(
        _ picture: TwinfeelerSprites.Picture, at origin: SIMD2<Int>, cell: SIMD2<Int>, cells: Int
    ) -> [SIMD2<Float>] {
        let step = picture.size / cells
        return (0..<4).map { index in
            let corner = (cell &+ [index % 2, index / 2]) &* step
            let texel = pointwiseMin(corner, picture.size &- 1)
            return (SIMD2<Float>(origin &+ texel) + 0.5) / Float(TwinfeelerSprites.side)
        }
    }

    private func append(
        _ corners: [SIMD3<Float>], uvs: [SIMD2<Float>], tints: [SIMD3<Float>], kind: Kind,
        to vertices: inout [Vertex]
    ) {
        for index in Self.triangles {
            let point = corners[index], tint = tints[index], uv = uvs[index]
            vertices.append(
                Vertex(
                    position: Vector3(point.x, point.y, point.z), color: Vector3(tint.x, tint.y, tint.z),
                    uv: Vector2(uv.x, uv.y), uv1: Vector2(kind.rawValue, 0)))
        }
    }
}
