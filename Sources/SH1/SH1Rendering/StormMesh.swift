import AtomicBase
import Metal
import SH1Assets
import SH1Game
import SHCore
import simd

/// The lightning of the last boss with its sparks, the wave that throws Harry back, the halo around the boss and the
/// fire that falls as it dies.
///
/// The sparks cover what is behind them, so the mesh keeps the order of the original's table: from the back to the
/// front, and the halo over everything.
@MainActor
final class StormMesh {
    static let id = "shr.map7_s03.storm"

    /// What a packet does to the picture behind it. The shader has the same numbers.
    private enum Kind: Float { case plain, adds, covers }

    /// Something in the room, which is drawn in the order of its distance.
    private struct Layer {
        let depth: Float
        let vertices: [Vertex]
    }

    /// How finely the halo is cut: the rings from its middle to its edge, and the corners of each.
    private struct Cut {
        let rings, corners: Int

        /// func_800E24A0
        static let original = Cut(rings: 6, corners: 16)
        static let fine = Cut(rings: 24, corners: 49)
    }

    /// Where the picture is taken from.
    struct Shot {
        /// In the renderer's space.
        let view: CameraView
        /// The renderer's origin on the map.
        let origin: SIMD3<Float>
        let fov: Float
        /// Whether the pictures and the halo are smooth, for Enhanced.
        let isSmooth: Bool
        /// Whether a scene has the camera, and not the player.
        let isStaged: Bool
        /// What the brightness screen has added to every pixel, 0 to 1.
        let brightness: Float

        /// The distance of the screen, in pixels.
        var projection: Float { 0.5 * StormMesh.logicalLines / tan(fov * .pi / 360) }
    }

    /// The picture of the original is this many lines high.
    nonisolated private static let logicalLines: Float = 255
    private static let triangles = [0, 1, 2, 2, 1, 3]
    /// The part of the picture that a piece of a bolt shows, in texels.
    private static let pieceSize = SIMD2<Float>(64, 127)
    /// Colors of a texture keep its brightness at this value.
    private static let neutral: Float = 128
    /// The first row of the embers is this far behind their middle, and each one a step closer. Metres: 410 and 10 places
    /// of the ordering table, 32 to a metre.
    private static let farthestEmbers: Float = 410 / 32, emberStep: Float = 10 / 32
    /// The halo is in front of everything, this far from the eye. Metres
    private static let front: Float = 0.06
    /// What the divider of the GTE yields for a point too close to it, and where the edges of its screen are.
    private static let mostScale: Float = 131071.0 / 65536, screen: Float = 1024
    /// Q8(16384) by the depth of the halo in Q8 gives its size, Q12. It grows no more within 1.5 m.
    private static let haloScale = 4_194_304, nearestHalo = 384, evenScale = 4096

    private let node = Node(name: "Storm")
    private let part: MeshComponent
    private let material: ShaderMaterial
    /// The colors of each kind of light on a grid, by its strength.
    private let waveColors: [LightningPicture.Wave.Look: [SIMD3<Float>]]
    private let star: StarShape
    private let profile: [Int]

    init(parent: Node, assets: CombatAssets) {
        waveColors = [
            .ring: assets.monsterIncubator.ringColors, .embers: assets.embers.colors, .beam: assets.embers.beamColors,
            .splash: assets.embers.splashColors,
        ].mapValues { colors in colors.map { SIMD3<Float>($0) / 255 } }
        star = StarShape(colors: assets.embers.starColors)
        profile = assets.halo.profile
        part = MeshComponent(mesh: Mesh(vertices: []))
        part.castsShadows = false
        let image = TextureAsset(
            width: LightningSheets.side, height: LightningSheets.height, bytes: assets.lightningSheets.rgba)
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
            header: header + "\n" + CombatPalette.kernel + CombatPalette.display, fragment: "Storm",
            shaders: SurfaceShaders())
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "storm_light", library: library))
    }

    func update(_ lightning: LightningPicture?, halo: [HaloCone], shot: Shot) {
        var layers = [Layer]()
        if let lightning {
            let palette = lightning.palette
            layers += lightning.pieces.compactMap { layer(of: $0, palette: palette, shot: shot) }
            layers += lightning.sparks.compactMap { layer(of: $0, shot: shot) }
            layers += lightning.waves.flatMap { self.layers(of: $0, shot: shot) }
            layers += lightning.stars.compactMap { layer(of: $0, shot: shot) }
        }
        var vertices = layers.sorted { $0.depth > $1.depth }.flatMap(\.vertices)
        for cone in halo { append(cone, shot: shot, to: &vertices) }
        node.isVisible = !vertices.isEmpty
        guard node.isVisible else { return }

        material.parameters.vector0 = SIMD4(shot.isSmooth ? 1 : 0, shot.brightness, 0, 0)
        part.mesh.mutateVertices { $0 = vertices }
    }

    // MARK: - Lightning

    private func layer(of piece: LightningPicture.Piece, palette: Int, shot: Shot) -> Layer? {
        let corners = piece.corners.map { $0 - shot.origin }
        let depth = simd_dot(corners.reduce(.zero, +) / Float(corners.count) - shot.view.eye, shot.view.forward)
        guard depth > 0 else { return nil }

        let first = SIMD2<Float>(0, piece.isOdd ? 0 : Self.pieceSize.y)
        let light = SIMD3(repeating: Float(piece.light) / Self.neutral)
        return Layer(
            depth: depth,
            vertices: Self.quad(
                corners,
                texels: Self.corners(
                    from: first, size: Self.pieceSize, line: LightningSheets.line(of: .bolt, palette: palette)),
                light: light, kind: .adds))
    }

    private func layer(of spark: LightningPicture.Spark, shot: Shot) -> Layer? {
        let view = shot.view, center = spark.position - shot.origin
        let depth = simd_dot(center - view.eye, view.forward)
        guard depth > 0, spark.light > 0 else { return nil }

        let frame = spark.frame, size = SIMD2<Float>(frame.size)
        let corners =
            switch spark.plane {
            case .screen: flat(spark, at: center, on: view)
            case .upright(let lean): upright(spark, leaning: lean, at: center, to: view)
            }
        // Only the flash has colors that add to the picture.
        let kind: Kind = frame.sheet == .sparks && !shot.isSmooth ? .covers : .adds
        return Layer(
            depth: depth,
            vertices: Self.quad(
                corners,
                texels: Self.corners(
                    from: SIMD2<Float>(frame.origin), size: size,
                    line: LightningSheets.line(of: frame.sheet, palette: spark.palette)),
                light: SIMD3(repeating: Float(spark.light) / Self.neutral), kind: kind))
    }

    /// func_800D8954
    private func flat(_ spark: LightningPicture.Spark, at center: SIMD3<Float>, on view: CameraView) -> [SIMD3<Float>] {
        let scale = spark.size / 256, start = -SIMD2<Float>(spark.frame.anchor) * scale
        return (0..<4).map { index in
            let place = start + SIMD2(Float(index % 2), Float(index / 2)) * SIMD2<Float>(spark.frame.size) * scale
            return center + view.right * place.x - view.up * place.y
        }
    }

    /// func_800D8D90. The size of the picture is only half of its width and height here.
    private func upright(
        _ spark: LightningPicture.Spark, leaning lean: Float, at center: SIMD3<Float>, to view: CameraView
    ) -> [SIMD3<Float>] {
        let extent = SIMD2<Float>(spark.frame.size) * spark.size / 256
        let right = simd_normalize(SIMD3(view.right.x, 0, view.right.z)), down = SIMD3<Float>(0, -1, 0)
        let sine = sin(lean), cosine = cos(lean)
        let across = right * cosine - down * sine, along = right * sine + down * cosine
        return (0..<4).map { index in
            center + across * (index % 2 == 0 ? -extent.x : extent.x) + along * (index / 2 == 0 ? -extent.y : extent.y)
        }
    }

    /// func_800DF418, func_800D77E4, func_800D625C and func_800D6C0C. The grid lies on the screen, as far away as the
    /// middle of the wave. The rows of the embers come closer from the top to the bottom.
    private func layers(of wave: LightningPicture.Wave, shot: Shot) -> [Layer] {
        let middle = simd_dot(wave.place - shot.origin - shot.view.eye, shot.view.forward)
        guard let palette = waveColors[wave.look], middle > 0 || wave.look == .embers else { return [] }

        let colors = wave.grid.map { palette[Int($0)] }, first = corner(of: wave, shot: shot)
        return (0..<wave.rows - 1).compactMap { row in
            let depth =
                wave.look == .embers ? max(middle, 0) + Self.farthestEmbers - Float(row) * Self.emberStep : middle
            var vertices = [Vertex]()
            for column in 0..<wave.columns - 1 {
                let index = row * wave.columns + column
                let indices = [index, index + 1, index + wave.columns, index + wave.columns + 1]
                guard indices.contains(where: { colors[$0] != .zero }) else { continue }

                for corner in Self.triangles {
                    let cell = SIMD2(column + corner % 2, row + corner / 2)
                    let pixel = first + SIMD2<Float>(cell) * wave.cell
                    vertices.append(
                        Self.vertex(point(at: pixel, depth: depth, shot: shot), color: colors[indices[corner]]))
                }
            }
            return vertices.isEmpty ? nil : Layer(depth: depth, vertices: vertices)
        }
    }

    /// The first corner of a grid from the middle of the screen, in pixels.
    private func corner(of wave: LightningPicture.Wave, shot: Shot) -> SIMD2<Float> {
        guard wave.origin != .screen else { return wave.corner }

        let place = wave.place - shot.origin, middle = project(place, shot: shot)
        if wave.origin == .place { return middle.pixel + wave.corner }

        // vbSetWorldScreenMatrix stretches the world before it turns it, so the error depends on where the camera looks.
        let stretch = SIMD3<Float>(1, ProgramView.stretch, 1), pixel = SIMD2<Float>(1, 1 / ProgramView.stretch)
        let eye = shot.view.eye, stretched = project(eye + (place - eye) * stretch, shot: shot)
        guard middle.depth > 0, stretched.depth > 0 else { return wave.corner * pixel }

        return middle.pixel + (wave.corner - stretched.pixel) * pixel
    }

    /// func_800D87D4
    private func layer(of star: LightningPicture.Star, shot: Shot) -> Layer? {
        let middle = project(star.position - shot.origin, shot: shot)
        let size = shot.projection * StarShape.scale / (max(middle.depth, 0) * StarShape.tableDepth + 1)
        guard size <= StarShape.largest else { return nil }

        let vertices = self.star.corners(size: size, angle: star.angle).map { corner in
            Self.vertex(
                point(at: middle.pixel + corner.place, depth: StarShape.depth, shot: shot), color: corner.color)
        }
        return Layer(depth: StarShape.depth, vertices: vertices)
    }

    // MARK: - Halo

    /// func_800E24A0 with func_800E2968 and func_800E2C28
    private func append(_ cone: HaloCone, shot: Shot, to vertices: inout [Vertex]) {
        let near = project(cone.near - shot.origin, shot: shot), far = project(cone.far - shot.origin, shot: shot)
        // The GTE turns a light behind the eye over and spreads it across the screen. The scenes use it to light Harry.
        guard near.depth > 0 || shot.isStaged || !shot.isSmooth else { return }

        let scale =
            cone.shrinks ? Self.haloScale / max(Int(max(near.depth, 0) * 256), Self.nearestHalo) : Self.evenScale
        let radius = Float((cone.radius * scale) >> 12), cut = shot.isSmooth ? Cut.fine : .original
        let rings = (0..<cut.rings).map { ring -> [Vertex] in
            let share = ring * 4096 / (cut.rings - 1), part = Float(share) / 4096
            let color = cone.color(at: HaloCone.level(at: share, in: profile)) / 255
            let center = near.pixel + (far.pixel - near.pixel) * part
            return (0..<cut.corners).map { index in
                let angle = 2 * Float.pi * Float(index) / Float(cut.corners - 1)
                let pixel = center + SIMD2(cos(angle), sin(angle)) * radius * part
                return Self.vertex(point(at: pixel, depth: Self.front, shot: shot), color: color)
            }
        }
        for (inner, outer) in zip(rings, rings.dropFirst()) {
            for index in 0..<cut.corners - 1 {
                let corners = [inner[index], inner[index + 1], outer[index], outer[index + 1]]
                vertices += Self.triangles.map { corners[$0] }
            }
        }
    }

    /// `Vw_TransformAndProjectPoint`. The pixel of a point from the middle of the screen, to the right and down.
    private func project(_ point: SIMD3<Float>, shot: Shot) -> (pixel: SIMD2<Float>, depth: Float) {
        let view = shot.view, way = point - view.eye, depth = simd_dot(way, view.forward)
        let scale = depth * 256 > shot.projection / 2 ? shot.projection / (depth * 256) : Self.mostScale
        let pixel = SIMD2(simd_dot(way, view.right), -simd_dot(way, view.up)) * 256 * scale
        let edge = SIMD2(repeating: Self.screen)
        return (simd_clamp(pixel, -edge, edge - 1), depth)
    }

    /// The point behind a pixel.
    private func point(at pixel: SIMD2<Float>, depth: Float, shot: Shot) -> SIMD3<Float> {
        let place = pixel * depth / shot.projection
        return shot.view.eye + shot.view.forward * depth + shot.view.right * place.x - shot.view.up * place.y
    }

    // MARK: - Packets

    /// - Parameter line: The first line of the picture that it is a part of.
    private static func corners(from first: SIMD2<Float>, size: SIMD2<Float>, line: Int) -> [SIMD2<Float>] {
        let start = first + [0, Float(line)]
        return (0..<4).map { start + SIMD2(Float($0 % 2), Float($0 / 2)) * size }
    }

    /// - Parameter texels: Where each corner is in the picture.
    private static func quad(
        _ corners: [SIMD3<Float>], texels: [SIMD2<Float>], light: SIMD3<Float>, kind: Kind
    ) -> [Vertex] {
        let size = SIMD2(Float(LightningSheets.side), Float(LightningSheets.height))
        return triangles.map { vertex(corners[$0], color: light, uv: texels[$0] / size, kind: kind) }
    }

    private static func vertex(
        _ point: SIMD3<Float>, color: SIMD3<Float>, uv: SIMD2<Float> = .zero, kind: Kind = .plain
    ) -> Vertex {
        Vertex(
            position: Vector3(point.x, point.y, point.z), color: Vector3(color.x, color.y, color.z),
            uv: Vector2(uv.x, uv.y), uv1: Vector2(kind.rawValue, 0))
    }
}
