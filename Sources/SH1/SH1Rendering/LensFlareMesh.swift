import AtomicBase
import SH1Assets
import SH1Game
import SHCore
import simd

/// Puts the sprites of ``LensFlare`` in front of the camera.
@MainActor
final class LensFlareMesh {
    static let id = "shr.night.flare"

    /// vcRetSmoothCamMvF takes a larger step within 1/60 s for a cut.
    private static let largestStep: Float = 0.2, largestPitch = Float(20) * .pi / 180
    private static let largestYaw = Float(30) * .pi / 180
    /// How far from the eye the sprites in front of everything stand, just beyond the near plane.
    private static let front: Float = 0.06

    /// The lines of the PAL picture, as in ``BeamMesh``.
    private static let screenHeight: Float = 255

    private(set) var flare = LensFlare(strength: 0)
    private let part = MeshComponent(mesh: Mesh(vertices: []))
    private let node = Node(name: "Lens flare")
    private var previous: (camera: CameraPose, time: Double)?

    init(parent: Node, atlas: LensFlareAtlas) {
        let texture = TextureAsset(
            width: LensFlareAtlas.width, height: LensFlareAtlas.height, bytes: atlas.rgba)
        part.material = ShaderMaterial(
            shaderID: Self.id, textures: [.generated(texture, colorEncoding: .linear)],
            fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        part.castsShadows = false
        node.addComponent(part)
        parent.addChild(node)
    }

    func remove() { node.removeFromParent() }

    /// - Parameters:
    ///   - intensity: From 0 to 1. At 0 the flare keeps its strength and stays away.
    ///   - camera: With the position relative to `view`.
    ///   - isHidden: Whether something stands between the eye and the lamp.
    func update(
        lamp: NightStreet.Lamp, intensity: Float, camera: CameraPose, view: CameraView, fov: Float, time: Double,
        isHidden: () -> Bool
    ) {
        let seconds = previous.map { Float(time - $0.time) } ?? 0
        let cut = previous.map { isCut(from: $0.camera, to: camera, seconds: seconds) } ?? true
        previous = (camera, time)

        let pixel = 2 * tan(fov * .pi / 360) / Self.screenHeight
        let axes = simd_float3x3(rows: [view.right, -view.up, view.forward])
        guard intensity > 0,
            let seen = LensFlare.View(
                lamp: axes * (lamp.position - view.eye), beam: axes * lamp.direction, projection: 1 / pixel)
        else {
            show([])
            return
        }

        let isVisible = !cut && seen.canShowCenter && !isHidden()
        flare.update(seen, intensity: intensity, centerVisible: isVisible, cut: cut, seconds: seconds)
        show(
            flare.sprites(seen, centerVisible: isVisible).flatMap {
                Self.vertices($0, depth: seen.depth / 256, pixel: pixel, view: view)
            })
    }

    private func show(_ vertices: [Vertex]) {
        guard !vertices.isEmpty || !part.mesh.vertices.isEmpty else { return }

        part.mesh.mutateVertices { $0 = vertices }
    }

    private func isCut(from old: CameraPose, to new: CameraPose, seconds: Float) -> Bool {
        let frames = min(4, max(1, seconds * 60))
        let yaw = abs((new.yaw - old.yaw).remainder(dividingBy: 2 * .pi)) * cos(new.pitch)
        return simd_distance(old.position, new.position) > Self.largestStep * frames
            || abs(new.pitch - old.pitch) > Self.largestPitch * frames || yaw > Self.largestYaw * frames
    }

    private static func vertices(
        _ sprite: LensFlare.Sprite, depth: Float, pixel: Float, view: CameraView
    ) -> [Vertex] {
        let distance: Float =
            switch sprite.layer {
            case .front: front
            case .lamp(let behind): depth + behind
            }
        let picture = sprite.picture, color = sprite.color / 128
        let left = Float(picture.column) + 0.5, side = Float(picture.side) - 1
        return [0, 1, 2, 2, 1, 3].map { index in
            let corner = sprite.corners[index] * pixel * distance
            let point = view.eye + view.forward * distance + view.right * corner.x - view.up * corner.y
            return Vertex(
                position: Vector3(point.x, point.y, point.z), color: Vector3(color.x, color.y, color.z),
                uv: Vector2(
                    (left + (index % 2 == 1 ? side : 0)) / Float(LensFlareAtlas.width),
                    (0.5 + (index > 1 ? side : 0)) / Float(LensFlareAtlas.height)),
                uv1: Vector2(sprite.subtracts ? 1 : 0, 0))
        }
    }
}
