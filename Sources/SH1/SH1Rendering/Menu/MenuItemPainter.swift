import SH1Assets
import SH1Game
import simd

/// The things that turn in the inventory: ItemScreen_ItemDraw. All of their faces are sorted by their distance and
/// drawn over each other, as on the console.
@MainActor
final class MenuItemPainter {
    private struct Model {
        let corners: [ItemModel.Corner]
        let picture: ScreenCanvas.Texture
        let tilt: SIMD2<Float>
    }

    private struct Face {
        let corners: [ScreenCanvas.Corner]
        let depth: Float
        let picture: ScreenCanvas.Texture
    }

    /// Q8. The camera stands this far in front of the middle.
    private static let distance: Float = 10240
    /// Where the picture has the size of the things, for pixels across and for half lines down.
    private static let projection = SIMD2<Float>(1000, 2000)
    /// Where the light goes: straight away from the camera, and from the left to the right.
    private static let lightDepth: Float = 20000, sideLight = SIMD3<Float>(1, 0, 0)
    /// What reaches every face.
    private static let ambient: Float = 0.25
    /// Q8. Things farther than this get less light, and none after a quarter of a turn of ``dimming``.
    private static let brightDepth: Float = 1024, dimming: Float = 4
    /// A whole turn of the original.
    private static let turn: Float = 4096

    private let load: (StoryItem) -> ItemModel?
    private var models = [StoryItem: Model]()

    /// - Parameter load: Reads a model as it comes up.
    init(load: @escaping (StoryItem) -> ItemModel?) { self.load = load }

    func paint(_ screen: InventoryScreen, on canvas: inout ScreenCanvas) {
        var faces = [Face]()
        for place in screen.ring.places {
            guard let item = place.slot.flatMap(screen.item(at:)) else { continue }

            let angle = (Float(place.position.z) + Self.brightDepth) / Self.dimming / Self.turn * 2 * .pi
            add(item, at: place, light: 1 - sin(angle), to: &faces)
        }
        if let item = screen.ring.hand.slot.flatMap(screen.item(at:)) {
            add(item, at: screen.ring.hand, light: 1, to: &faces)
        }

        for face in faces.sorted(by: { $0.depth > $1.depth }) {
            canvas.triangle(face.corners[0], face.corners[1], face.corners[2], texture: face.picture)
        }
    }

    private func add(_ item: StoryItem, at place: ItemRing.Place, light: Float, to faces: inout [Face]) {
        guard place.scale > 0, let model = model(of: item) else { return }

        let position = SIMD3<Float>(place.position)
        let turn =
            simd_quatf(angle: Float(place.turn) / Self.turn * 2 * .pi, axis: [0, 1, 0])
            * simd_quatf(angle: model.tilt.x, axis: [1, 0, 0]) * simd_quatf(angle: model.tilt.y, axis: [0, 0, 1])
        let away = simd_normalize(SIMD3(position.x, position.y, position.z + Self.lightDepth))
        let size = SIMD2(Float(model.picture.width), Float(model.picture.height))

        for start in stride(from: 0, to: model.corners.count, by: 3) {
            let points = (0..<3).map {
                turn.act(model.corners[start + $0].position * Float(place.scale) / 4096) + position
                    + [0, 0, Self.distance]
            }
            guard points.allSatisfy({ $0.z > 0 }) else { continue }

            let flat = points.map { SIMD2($0.x, $0.y) * Self.projection / $0.z }
            // The console leaves out what shows its back.
            guard simd_cross(flat[1] - flat[0], flat[2] - flat[0]).z > 0 else { continue }

            let corners = (0..<3).map { index -> ScreenCanvas.Corner in
                let corner = model.corners[start + index], normal = turn.act(corner.normal)
                let lit = max(0, -simd_dot(normal, away)) + max(0, -simd_dot(normal, Self.sideLight))
                let shade = min(255, (Self.ambient + lit * light) * ScreenCanvas.Corner.neutral.x)
                return ScreenCanvas.Corner(
                    point: flat[index], color: SIMD3(repeating: shade), texel: corner.uv * size)
            }
            faces.append(Face(corners: corners, depth: points.map(\.z).reduce(0, +), picture: model.picture))
        }
    }

    private func model(of item: StoryItem) -> Model? {
        if let model = models[item] { return model }

        guard let file = load(item) else { return nil }

        let model = Model(corners: file.corners, picture: ScreenCanvas.Texture(file.picture), tilt: file.tilt)
        models[item] = model
        return model
    }
}
