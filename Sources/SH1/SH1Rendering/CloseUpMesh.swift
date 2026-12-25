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
    /// Less than this is a hole in a solid face.
    private static let solidAlpha: Float = 0.5
    /// Where the two lights shine from.
    private static let lights = [simd_normalize(SIMD3<Float>(0, -64, -11632)), SIMD3<Float>(-1, 0, 0)]

    /// The faces of one kind, solid or see-through.
    private struct Part {
        let corners: [ItemModel.Corner]
        let mesh: MeshComponent
    }

    private let node = Node(name: "Close-up")
    private let load: (StoryItem) -> ItemModel?
    private var shown: StoryItem?
    private var tilt = SIMD2<Float>.zero
    private var parts = [Part]()

    /// - Parameter load: Reads a model as it comes up.
    init(parent: Node, load: @escaping (StoryItem) -> ItemModel?) {
        self.load = load
        parent.addChild(node)
    }

    /// - Parameter view: In the scene.
    func update(_ closeUp: ItemCloseUp?, view: CameraView) {
        node.isVisible = closeUp != nil
        if closeUp?.item != shown { install(closeUp?.item) }
        guard let closeUp else { return }

        let turn =
            simd_quatf(angle: closeUp.angle, axis: [0, 1, 0]) * simd_quatf(angle: tilt.x, axis: [1, 0, 0])
            * simd_quatf(angle: tilt.y, axis: [0, 0, 1])
        // Picking up keeps the projection of the room. Only the inventory has its own.
        for part in parts {
            part.mesh.mesh.mutateVertices { vertices in
                for (index, corner) in part.corners.enumerated() {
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
    }

    private func install(_ item: StoryItem?) {
        for part in parts { node.removeComponent(part.mesh) }
        parts = []
        shown = item
        guard let item, let model = load(item) else { return }

        tilt = model.tilt
        for isTranslucent in [false, true] {
            let corners = model.corners.filter { $0.isTranslucent == isTranslucent }
            guard !corners.isEmpty else { continue }

            let mesh = Self.mesh(corners, picture: model.picture, isTranslucent: isTranslucent)
            node.addComponent(mesh)
            parts.append(Part(corners: corners, mesh: mesh))
        }
    }

    private static func mesh(
        _ corners: [ItemModel.Corner], picture: DiscPicture, isTranslucent: Bool
    ) -> MeshComponent {
        var pixels = picture.rgba
        if isTranslucent {
            for alpha in stride(from: 3, to: pixels.count, by: 4) { pixels[alpha] /= 2 }
        }

        let image = TextureAsset(width: picture.width, height: picture.height, bytes: pixels)
        let mesh = MeshComponent(
            mesh: Mesh(
                vertices: corners.map { Vertex(position: .zero, color: .zero, uv: Vector2($0.uv.x, $0.uv.y)) }))
        let material = TextureMaterial(
            diffuse: .generated(image), lightingEnabled: false, usesVertexColor: true,
            opacityThreshold: isTranslucent ? 0 : solidAlpha, cullMode: .none)
        material.blendMode = isTranslucent ? .alphaBlend : .opaque
        mesh.material = material
        mesh.castsShadows = false
        return mesh
    }

    /// The factor of the original for encoded colors. The engine brings the color of a vertex to linear light.
    ///
    /// The original asks for an ambient light of one half when it loads the thing. The room is drawn before the thing in
    /// every frame and sets the same registers to zero, so a face that looks away from both lights is black.
    static func light(on normal: SIMD3<Float>) -> Float {
        min(lights.reduce(0) { $0 + max(0, simd_dot(normal, $1)) }, brightest)
    }
}
