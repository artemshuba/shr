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

    /// The share of each channel in the brightness of a color on the screen.
    private static let luma = SIMD3<Float>(0.299, 0.587, 0.114)

    /// The lines of the PAL picture, as in ``BeamMesh``.
    private static let screenHeight: Float = 255

    /// The original's glow is yellow around a cold light. With this it takes the color of ``StreetLights``.
    var matchesLamp = false {
        didSet {
            guard matchesLamp != oldValue else { return }

            part.material = matchesLamp ? cold : warm
        }
    }

    private(set) var flare = LensFlare(strength: 0)
    private let warm, cold: ShaderMaterial
    private let part = MeshComponent(mesh: Mesh(vertices: []))
    private let node = Node(name: "Lens flare")
    private var previous: (camera: CameraPose, time: Double)?

    init(parent: Node, atlas: LensFlareAtlas) {
        warm = Self.material(atlas.rgba)
        cold = Self.material(Self.recolored(atlas.rgba))
        part.material = warm
        part.castsShadows = false
        node.addComponent(part)
        parent.addChild(node)
    }

    private static func material(_ rgba: [UInt8]) -> ShaderMaterial {
        let texture = TextureAsset(width: LensFlareAtlas.width, height: LensFlareAtlas.height, bytes: rgba)
        return ShaderMaterial(
            shaderID: id, textures: [.generated(texture, colorEncoding: .linear)],
            fallbackSurface: ShaderWarmup.clear, fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend,
            cullMode: .none)
    }

    /// Gives the glow and the streaks the color of the lamp and keeps their brightness. The rings are reflections in
    /// a lens and stay as they are.
    static func recolored(_ rgba: [UInt8]) -> [UInt8] {
        let lamp = StreetLights.lampColor
        let color = SIMD3(lamp.x, lamp.y, lamp.z) / simd_dot(SIMD3(lamp.x, lamp.y, lamp.z), luma)
        let ring = LensFlareAtlas.Picture.ring.column..<LensFlareAtlas.Picture.ring.column + LensFlareAtlas.cell
        var result = rgba
        for start in stride(from: 0, to: rgba.count, by: 4)
        where !ring.contains(start / 4 % LensFlareAtlas.width) {
            let texel = SIMD3(Float(rgba[start]), Float(rgba[start + 1]), Float(rgba[start + 2]))
            let shade = simd_min(color * simd_dot(texel, luma), SIMD3(repeating: 255))
            for channel in 0..<3 { result[start + channel] = UInt8(shade[channel]) }
        }

        return result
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
                vertices($0, depth: seen.depth / 256, pixel: pixel, view: view)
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

    private func vertices(
        _ sprite: LensFlare.Sprite, depth: Float, pixel: Float, view: CameraView
    ) -> [Vertex] {
        let distance: Float =
            switch sprite.layer {
            case .front: Self.front
            case .lamp(let behind): depth + behind
            }
        let picture = sprite.picture
        var color = sprite.color / 128
        // Only the sprite that corrects the yellow has a color of its own.
        if matchesLamp, picture == .glow { color = SIMD3(repeating: color.sum() / 3) }
        let left = Float(picture.column) + 0.5, side = Float(picture.side) - 1
        return [0, 1, 2, 2, 1, 3].map { index in
            let corner = sprite.corners[index] * pixel * distance
            let point = view.eye + view.forward * distance + view.right * corner.x - view.up * corner.y
            // The corners run clockwise, so the engine turns the normal around.
            let normal = view.forward
            return Vertex(
                position: Vector3(point.x, point.y, point.z), color: Vector3(color.x, color.y, color.z),
                normal: Vector3(normal.x, normal.y, normal.z),
                uv: Vector2(
                    (left + (index % 2 == 1 ? side : 0)) / Float(LensFlareAtlas.width),
                    (0.5 + (index > 1 ? side : 0)) / Float(LensFlareAtlas.height)),
                uv1: Vector2(sprite.subtracts ? 1 : 0, 0))
        }
    }
}
