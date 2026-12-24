import AtomicBase
import SH1Assets
import SH1Game
import SHCore
import simd

/// The thing that turns in front of the camera: Gfx_PickupItemAnimate and the lights of the inventory.
@MainActor
final class CloseUpMesh {
    /// Units of the model, with Y down. The thing stands this far below the axis of the camera and before it.
    private static let drop: Float = 64, distance: Float = 1872
    /// Metres before the camera. Nothing of the room comes this close.
    private static let depth: Float = 0.15
    /// The most that light makes of a face.
    private static let brightest: Float = 255.0 / 128
    /// Where the two lights shine from.
    private static let lights = [simd_normalize(SIMD3<Float>(0, -64, -11632)), SIMD3<Float>(-1, 0, 0)]

    private let node = Node(name: "Close-up")
    private let items: [StoryItem: ItemModel]
    private var shown: StoryItem?
    private var part: MeshComponent?

    init(parent: Node, items: [StoryItem: ItemModel]) {
        self.items = items
        parent.addChild(node)
    }

    /// - Parameter view: In the scene.
    func update(_ closeUp: ItemCloseUp?, view: CameraView) {
        node.isVisible = closeUp != nil
        if closeUp?.item != shown { install(closeUp?.item) }
        guard let closeUp, let part, let model = items[closeUp.item] else { return }

        let tilt = closeUp.item.tilt
        let turn =
            simd_quatf(angle: closeUp.angle, axis: [0, 1, 0]) * simd_quatf(angle: tilt.x, axis: [1, 0, 0])
            * simd_quatf(angle: tilt.y, axis: [0, 0, 1])
        // Picking up keeps the projection of the room. Only the inventory has its own.
        part.mesh.mutateVertices { vertices in
            for (index, corner) in model.corners.enumerated() {
                let point = turn.act(corner.position * closeUp.scale) + [0, Self.drop, Self.distance]
                let depth = Self.depth * point.z / Self.distance
                let side = SIMD2(point.x, -point.y) / point.z * depth
                let place = view.eye + view.forward * depth + view.right * side.x + view.up * side.y
                let light = Self.light(on: turn.act(corner.normal))
                vertices[index].position = Vector3(place.x, place.y, place.z)
                vertices[index].color = Vector3(light, light, light)
            }
        }
    }

    private func install(_ item: StoryItem?) {
        if let part { node.removeComponent(part) }
        part = nil
        shown = item
        guard let item, let model = items[item] else { return }

        let picture = model.picture
        let image = TextureAsset(width: picture.width, height: picture.height, bytes: picture.rgba)
        let part = MeshComponent(
            mesh: Mesh(
                vertices: model.corners.map {
                    Vertex(position: .zero, color: .zero, uv: Vector2($0.uv.x, $0.uv.y))
                }))
        part.material = TextureMaterial(
            diffuse: .generated(image), lightingEnabled: false, usesVertexColor: true, opacityThreshold: 0.5,
            cullMode: .none)
        part.castsShadows = false
        node.addComponent(part)
        self.part = part
    }

    /// The factor of the original for encoded colors. The engine brings the color of a vertex to linear light.
    ///
    /// The original asks for an ambient light of one half when it loads the thing. The room is drawn before the thing in
    /// every frame and sets the same registers to zero, so a face that looks away from both lights is black.
    static func light(on normal: SIMD3<Float>) -> Float {
        min(lights.reduce(0) { $0 + max(0, simd_dot(normal, $1)) }, brightest)
    }
}
