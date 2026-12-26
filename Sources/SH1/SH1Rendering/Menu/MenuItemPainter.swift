import SH1Assets
import SH1Game
import simd

/// The things that turn in the inventory: ItemScreen_ItemDraw. All of their faces are sorted by their distance and
/// drawn over each other, as on the console.
@MainActor
final class MenuItemPainter {
    /// Where a thing is, and how it has turned.
    private struct Pose {
        /// Q8, on the axes of the disc.
        let position: SIMD3<Float>
        /// Around the upright axis, 4096 for a whole turn.
        let turn: Int
        var scale: Float = 1
        /// Radians around the other two axes. Nil for the usual ones of the thing.
        var tilt: SIMD2<Float>?
        /// What reaches the thing of the two lights, from 0 to 1.
        let light: Float
    }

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
    /// Where the picture has the size of the things, for pixels across and for half lines down. GsIDMATRIX2 stretches
    /// it for the lines of a European screen: 8704 of 4096 instead of two.
    private static let projection = SIMD2<Float>(1000, 2125)
    /// Where the light goes: straight away from the camera, and from the left to the right.
    private static let lightDepth: Float = 20000, sideLight = SIMD3<Float>(1, 0, 0)
    /// What reaches every face.
    private static let ambient: Float = 0.25
    /// Q8. Things farther than this get less light, and none after a quarter of a turn of ``dimming``.
    private static let brightDepth: Float = 1024, dimming: Float = 4
    /// A whole turn of the original.
    private static let turn: Float = 4096
    /// Q8 for the places of the things after the game.
    private static let unit: Float = 256
    private static let prizePlaces: [(StoryItem, SIMD3<Float>)] = [
        (.gasoline, [0, -3.25, 20]), (.chainsaw, [-3.03125, -1.5, 20]), (.drill, [3.03125, -1.5, 20]),
        (.katana, [-3.03125, 2, 20]), (.channelingStone, [3.03125, 2, 20]), (.hyperBlaster, [0, 3.75, 20]),
    ]
    private static let prizeTilt = SIMD2<Float>(repeating: .pi / 4)

    private let load: (StoryItem) -> ItemModel?
    private var models = [StoryItem: Model]()

    /// - Parameter load: Reads a model as it comes up.
    init(load: @escaping (StoryItem) -> ItemModel?) { self.load = load }

    func paint(_ screen: InventoryScreen, on canvas: inout ScreenCanvas) {
        var faces = [Face]()
        for place in screen.ring.places {
            guard let item = place.slot.flatMap(screen.item(at:)) else { continue }

            let angle = (Float(place.position.z) + Self.brightDepth) / Self.dimming / Self.turn * 2 * .pi
            add(item, in: Self.pose(place, light: 1 - sin(angle)), to: &faces)
        }
        if let item = screen.ring.hand.slot.flatMap(screen.item(at:)) {
            add(item, in: Self.pose(screen.ring.hand, light: 1), to: &faces)
        }
        draw(faces, on: &canvas)
    }

    /// Gfx_Results_ItemsPosition and Gfx_Results_ItemsDisplay: what the next game offers, without the light getting
    /// less with the distance.
    func paint(_ screen: ResultsScreen, on canvas: inout ScreenCanvas) {
        var faces = [Face]()
        for (item, place) in Self.prizePlaces where screen.result.prizes.contains(item) {
            let position = place * Self.unit
            add(
                item, in: Pose(position: position, turn: screen.turn, tilt: Self.prizeTilt, light: 1), to: &faces)
        }
        draw(faces, on: &canvas)
    }

    private static func pose(_ place: ItemRing.Place, light: Float) -> Pose {
        Pose(
            position: SIMD3<Float>(place.position), turn: place.turn, scale: Float(place.scale) / 4096, light: light)
    }

    private func draw(_ faces: [Face], on canvas: inout ScreenCanvas) {
        for face in faces.sorted(by: { $0.depth > $1.depth }) {
            canvas.triangle(face.corners[0], face.corners[1], face.corners[2], texture: face.picture)
        }
    }

    private func add(_ item: StoryItem, in pose: Pose, to faces: inout [Face]) {
        guard pose.scale > 0, let model = model(of: item) else { return }

        let position = pose.position, tilt = pose.tilt ?? model.tilt
        let turn =
            simd_quatf(angle: Float(pose.turn) / Self.turn * 2 * .pi, axis: [0, 1, 0])
            * simd_quatf(angle: tilt.x, axis: [1, 0, 0]) * simd_quatf(angle: tilt.y, axis: [0, 0, 1])
        let away = simd_normalize(SIMD3(position.x, position.y, position.z + Self.lightDepth))
        let size = SIMD2(Float(model.picture.width), Float(model.picture.height))

        for start in stride(from: 0, to: model.corners.count, by: 3) {
            let points = (0..<3).map {
                turn.act(model.corners[start + $0].position * pose.scale) + position
                    + [0, 0, Self.distance]
            }
            guard points.allSatisfy({ $0.z > 0 }) else { continue }

            let flat = points.map { SIMD2($0.x, $0.y) * Self.projection / $0.z }
            // The console leaves out what shows its back.
            guard simd_cross(flat[1] - flat[0], flat[2] - flat[0]).z > 0 else { continue }

            let corners = (0..<3).map { index -> ScreenCanvas.Corner in
                let corner = model.corners[start + index], normal = turn.act(corner.normal)
                let lit = max(0, -simd_dot(normal, away)) + max(0, -simd_dot(normal, Self.sideLight))
                let shade = min(255, (Self.ambient + lit * pose.light) * ScreenCanvas.Corner.neutral.x)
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
