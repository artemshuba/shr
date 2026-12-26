import AtomicBase
import Foundation
import SH1Assets
import SH1Game
import SHCore
import simd

/// The water of the sewers in the light of the flashlight, the second half of shLensFlareExec.
///
/// Without the lamp the water is as black as the air above it. The lamp leaves a round light on it, which nothing but
/// the dark of the waves makes look like water. The original draws all of this before the rest of the picture, so that
/// every surface covers it.
@MainActor
final class WaterMesh {
    static let id = "shr.water"

    /// The light on the water in front of the lamp, func_8008EA68. Its parts lie on the ground, metres to the front.
    private enum Pool {
        static let sides = 8
        static let tip: Float = 0.7
        static let inner = (middle: Float(1.2), radius: Float(0.8), height: Float(0))
        static let outer = (middle: Float(1.5), radius: Float(2.2), height: Float(-0.2))
        /// The colors at the tip, on the inner and on the outer ring: under the waves, and over them.
        static let deep: [SIMD3<Float>] = [[24, 22, 12], [20, 18, 12], [4, 4, 4]]
        static let shallow: [SIMD3<Float>] = [[8, 8, 4], [4, 8, 4], [0, 0, 0]]
    }

    /// The lamp in the water, func_8008E794.
    private enum Reflection {
        /// Half of its size on the screen, in pixels.
        static let size = SIMD2<Float>(24, 48)
        static let color = SIMD3<Float>(64, 56, 40)
        /// The lamp has to turn this much towards the camera, and is at its brightest a quarter of a turn later.
        static let turn = Float(40) * .pi / 180
        /// Metres from the eye
        static let nearest: Float = 0.5
        /// The corners of the picture on the corners of the sprite.
        static let corners: [SIMD2<Float>] = [[0, 31], [0, 0], [63, 31], [63, 0]]
    }

    private static let triangles = [0, 1, 2, 2, 1, 3]
    /// The pictures of the PAL version in a second.
    private static let pictureRate = 25.0
    /// Colors of a texture keep its brightness at this value.
    private static let neutral: Float = 128
    /// How much of the waves the water takes out of the light.
    private static let waves = SIMD3<Float>(repeating: 56)
    /// From the corner of a texel to its middle.
    private static let middle: Float = 0.5
    /// Faces farther from the lamp than this have no light on them. Metres
    private static let reach: Float = 12
    /// Transparent things are drawn in the order of their middles. A point so far down brings this mesh to the front.
    private static let anchor = Vector3(0, -10_000, 0)

    private let node = Node(name: "Water")
    private let part = MeshComponent(mesh: Mesh(vertices: []))
    private let material: ShaderMaterial
    private let zones: [WaterZone]
    /// Three for each triangle, on the map.
    private let corners: [MapWater.Corner]
    /// The renderer's origin on the map.
    private let origin: SIMD3<Float>

    init(parent: Node, water: MapWater, origin: SIMD3<Float>) {
        self.origin = origin
        zones = water.zones
        corners = water.corners
        material = StormMesh.material(
            TextureAsset(width: WaterSheet.width, height: WaterSheet.height, bytes: water.sheet.rgba), shader: Self.id)
        part.castsShadows = false
        part.material = material
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
        ShaderWarmup.add([Self.id], to: parent)
    }

    /// - Parameters:
    ///   - lamp: Nil while it does not shine.
    ///   - time: Of the scene, in seconds.
    ///   - brightness: What the brightness screen has added to every pixel, 0 to 1.
    func update(lamp: NightStreet.Lamp?, view: CameraView, fov: Float, time: Double, brightness: Float) {
        let pixel = PALCamera.pixel(fov: fov)
        guard let lamp, let zone = zones.first(where: { $0.contains(lamp.position + origin) }),
            let seen = LensFlare.View(lamp, in: view, projection: 1 / pixel)
        else {
            node.isVisible = false
            return
        }

        let height = zone.height - origin.y
        let step = Int((time * Self.pictureRate).rounded(.down)) % WaterSheet.steps
        let vertices =
            pool(under: lamp, height: height, colors: Pool.deep, kind: .coversPlain)
            + reflection(of: lamp, height: height, angle: seen.angle, view: view, pixel: pixel)
            + waves(around: lamp, step: step)
            + pool(under: lamp, height: height, colors: Pool.shallow, kind: .plain)
        let anchor = Vertex(position: Self.anchor, color: .zero, uv: .zero)
        node.isVisible = true
        material.parameters.vector0 = SIMD4(0, brightness, 0, 0)
        part.mesh.mutateVertices { $0 = vertices + [anchor, anchor, anchor] }
    }

    // MARK: - The parts in the order that they are drawn

    private func pool(
        under lamp: NightStreet.Lamp, height: Float, colors: [SIMD3<Float>], kind: StormMesh.Kind
    ) -> [Vertex] {
        let yaw = atan2(lamp.direction.x, lamp.direction.z)
        let ahead = SIMD3(sin(yaw), 0, cos(yaw)), aside = SIMD3(cos(yaw), 0, -sin(yaw))
        let middle = SIMD3(lamp.position.x, height, lamp.position.z)
        func point(_ ring: (middle: Float, radius: Float, height: Float), _ side: Int) -> SIMD3<Float> {
            let angle = Float(side) * 2 * .pi / Float(Pool.sides)
            let place = aside * (sin(angle) * ring.radius) + ahead * (ring.middle + cos(angle) * ring.radius)
            return middle + place + [0, ring.height, 0]
        }

        let shades = colors.map { $0 / 255 }, tip = middle + ahead * Pool.tip
        return (0..<Pool.sides).flatMap { side in
            let near = [point(Pool.inner, side), point(Pool.inner, side + 1)]
            let far = [point(Pool.outer, side), point(Pool.outer, side + 1)]
            let points = [tip, near[0], near[1]] + Self.triangles.map { (near + far)[$0] }
            let colors = [shades[0], shades[1], shades[1]] + Self.triangles.map { shades[1 + $0 / 2] }
            return zip(points, colors).map { Self.vertex($0, color: $1, kind: kind) }
        }
    }

    private func reflection(
        of lamp: NightStreet.Lamp, height: Float, angle: Float, view: CameraView, pixel: Float
    ) -> [Vertex] {
        let mirrored = SIMD3(lamp.position.x, 2 * height - lamp.position.y, lamp.position.z)
        let strength = sin(min(angle - Reflection.turn, .pi / 2)), depth = view.depth(of: mirrored)
        guard strength > 0, depth >= Reflection.nearest else { return [] }

        let color = Reflection.color * strength / Self.neutral, corner = SIMD2<Float>(WaterSheet.reflectionCorner)
        let half = Reflection.size * pixel * depth
        return Self.triangles.map { index in
            let x = index % 2 == 0 ? -half.x : half.x, y = index < 2 ? half.y : -half.y
            return Self.vertex(
                mirrored + view.pictureRight * x + view.pictureUp * y, color: color, kind: .adds,
                texel: corner + Reflection.corners[index])
        }
    }

    private func waves(around lamp: NightStreet.Lamp, step: Int) -> [Vertex] {
        let color = Self.waves / Self.neutral, start = SIMD2<Float>(WaterSheet.corner(of: step))
        let middle = lamp.position + origin
        return stride(from: 0, to: corners.count, by: 3).flatMap { first in
            let face = corners[first..<first + 3]
            guard face.contains(where: { simd_distance($0.position, middle) < Self.reach }) else {
                return [Vertex]()
            }

            return face.map {
                Self.vertex($0.position - origin, color: color, kind: .subtracts, texel: start + $0.texel)
            }
        }
    }

    private static func vertex(
        _ point: SIMD3<Float>, color: SIMD3<Float>, kind: StormMesh.Kind, texel: SIMD2<Float> = .zero
    ) -> Vertex {
        let uv = (texel + middle) / SIMD2(Float(WaterSheet.width), Float(WaterSheet.height))
        return Vertex(
            position: Vector3(point.x, point.y, point.z), color: Vector3(color.x, color.y, color.z),
            uv: Vector2(uv.x, uv.y), uv1: Vector2(kind.rawValue, 0))
    }
}
