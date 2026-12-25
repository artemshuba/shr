import AtomicBase
import SH1Assets
import SH1Game
import SHCore
import simd

/// The drool of the Split Head as the sprites of drool.c: drops, what they leave on the floor and the threads in the
/// open jaws. They add a quarter of their color to the picture like the flames of the ``PitFireMesh``.
@MainActor
final class DroolMesh {
    private static let triangles = [0, 1, 2, 2, 1, 3]
    /// The picture of the original is this many lines high.
    private static let logicalLines: Float = 256
    /// Sprites with this color show their picture as it is.
    private static let neutral: Float = 128
    /// Keeps a splat above the floor, metres.
    private static let lift: Float = 0.003
    private static let hidden = Vertex(position: .zero, color: .zero, uv: .zero)

    /// Where the picture is taken from.
    struct Shot {
        let view: CameraView
        /// The renderer's origin on the map.
        let origin: SIMD3<Float>
        let fov: Float
    }

    private let node = Node(name: "Drool")
    private let part: MeshComponent

    init(parent: Node, sprites: DroolSprites) {
        part = MeshComponent(mesh: Mesh(vertices: []))
        part.castsShadows = false
        let image = TextureAsset(width: DroolSprites.width, height: DroolSprites.height, bytes: sprites.rgba)
        part.material = ShaderMaterial(
            shaderID: PitFireMesh.id, textures: [.generated(image, colorEncoding: .linear)],
            fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
    }

    func update(_ effects: CombatEffects?, light: LampLevel?, shot: Shot) {
        guard let effects, let light, !effects.drool.isEmpty || !effects.strands.isEmpty else {
            node.isVisible = false
            return
        }

        node.isVisible = true
        part.mesh.mutateVertices { vertices in
            vertices.removeAll(keepingCapacity: true)
            for drop in effects.drool { append(drop, light: light, shot: shot, to: &vertices) }
            for strand in effects.strands { append(strand, light: light, shot: shot, to: &vertices) }
            // A mesh without vertices is no mesh.
            if vertices.isEmpty { vertices = Array(repeating: Self.hidden, count: 3) }
        }
    }

    private func append(_ drop: DroolDrop, light: LampLevel, shot: Shot, to vertices: inout [Vertex]) {
        let pitch = Int((asin(max(-1, min(1, shot.view.forward.y))) * 2048 / .pi).rounded())
        let extent = drop.extent(pitch: pitch)
        var center = drop.point - shot.origin
        let across: SIMD3<Float>, up: SIMD3<Float>
        if drop.isFlat {
            center.y += Self.lift
            across = [extent.x, 0, 0]
            up = [0, 0, -extent.y]
        } else {
            across = shot.view.right * extent.x
            up = shot.view.up * extent.y
        }
        append(
            [center + up - across, center + up + across, center - up - across, center - up + across],
            texel: { drop.tile.texel($0) }, brightness: drop.brightness(light: light.level(at: drop.position)),
            to: &vertices)
    }

    private func append(_ strand: DroolStrand, light: LampLevel, shot: Shot, to vertices: inout [Vertex]) {
        let view = shot.view, pixel = 2 * tan(shot.fov * .pi / 360) / Self.logicalLines
        let ends = strand.ends.map { $0 - shot.origin }
        let depths = ends.map { simd_dot($0 - view.eye, view.forward) }
        guard let near = depths.min(), let far = depths.max(), near > 0 else { return }

        let depth = (near * 3 + far) / 4, width = max(strand.halfWidth / (depth * pixel), 1)
        // On the screen with Y down. The original swaps the parts of the way along the thread, which turns only level
        // and upright ones by a right angle.
        func place(_ end: Int) -> SIMD2<Float> {
            let ray = ends[end] - view.eye
            return SIMD2(simd_dot(ray, view.right), -simd_dot(ray, view.up)) / depths[end]
        }
        let way = place(1) - place(0), length = simd_length(way)
        let side = length > 0 ? SIMD2(way.y, way.x) / length * width * pixel : SIMD2(0, width * pixel)

        func corner(_ end: Int, _ sign: Float) -> SIMD3<Float> {
            ends[end] + (view.right * side.x - view.up * side.y) * sign * depths[end]
        }
        let line = DroolSprites.strands + strand.picture * DroolSprites.strandHeight
        append(
            [corner(0, -1), corner(1, -1), corner(0, 1), corner(1, 1)],
            texel: { corner in
                [corner & 1 == 0 ? 0 : DroolSprites.width - 1, line + (corner >> 1) * (DroolSprites.strandHeight - 1)]
            }, brightness: strand.brightness(light: light.level(at: (strand.from &+ strand.to) &>> 1)), to: &vertices)
    }

    private func append(
        _ corners: [SIMD3<Float>], texel: (Int) -> SIMD2<Int>, brightness: Int, to vertices: inout [Vertex]
    ) {
        let size = SIMD2(Float(DroolSprites.width), Float(DroolSprites.height)), tint = Float(brightness) / Self.neutral
        for index in Self.triangles {
            let uv = (SIMD2<Float>(texel(index)) + 0.5) / size, point = corners[index]
            vertices.append(
                Vertex(
                    position: Vector3(point.x, point.y, point.z), color: Vector3(tint, tint, tint),
                    uv: Vector2(uv.x, uv.y)))
        }
    }
}
