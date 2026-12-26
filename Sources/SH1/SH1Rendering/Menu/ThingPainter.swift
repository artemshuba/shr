import SH1Assets
import SH1Game
import simd

/// The things that a scene turns before the camera of the inventory, and the light around them: ItemScreen_ItemDraw.
@MainActor
final class ThingPainter {
    private struct Model {
        let corners: [ItemModel.Corner]
        let picture: ScreenCanvas.Texture
    }

    private struct Key: Hashable {
        let file, part: Int
    }

    private struct Face {
        let corners: [ScreenCanvas.Corner]
        let depth: Float
        let picture: ScreenCanvas.Texture
    }

    /// Q8. The camera stands this far in front of the middle.
    private static let distance: Float = 10240
    /// Half lines are half as high as pixels are wide.
    private static let halfLines = SIMD2<Float>(1, 2)
    /// GsIDMATRIX2: the scenes stretch the picture for the lines of a European screen. The inventory does not.
    private static let stretch = SIMD2<Float>(1, 1.0625)
    /// Q8. Things farther than this get less light, and those closer more: a wave with a quarter of the way as its
    /// angle.
    private static let brightDepth: Float = 1024, dimming: Float = 4
    /// A whole turn of the original, and its 1.0.
    private static let turn: Float = 4096, one: Float = 4096
    private static let white: Float = 255

    private let load: (ThingPicture.Thing) -> ItemModel?
    private var models = [Key: Model]()

    /// - Parameter load: Reads a model as it comes up.
    init(load: @escaping (ThingPicture.Thing) -> ItemModel?) { self.load = load }

    /// The shapes belong to the second table of the console, which covers the first one with the things.
    func paint(_ picture: ThingPicture, on canvas: inout ScreenCanvas) {
        let faces = picture.things.flatMap { faces(of: $0, in: picture) }
        for face in faces.sorted(by: { $0.depth > $1.depth }) {
            canvas.triangle(face.corners[0], face.corners[1], face.corners[2], texture: face.picture)
        }

        for shape in picture.shapes {
            let corners = shape.corners.map {
                ScreenCanvas.Corner(
                    point: SIMD2<Float>($0.point) * Self.halfLines, color: SIMD3<Float>($0.color))
            }
            if corners.count == 3 {
                canvas.triangle(corners[0], corners[1], corners[2], blend: .add)
            } else {
                canvas.quad(corners, blend: .add)
            }
        }
    }

    private func faces(of thing: ThingPicture.Thing, in picture: ThingPicture) -> [Face] {
        guard let model = model(of: thing) else { return [] }

        let position = SIMD3<Float>(thing.position), scale = Float(thing.scale) / Self.one
        let angles = SIMD3<Float>(thing.turn) / Self.turn * 2 * .pi
        let turn =
            simd_quatf(angle: angles.y, axis: [0, 1, 0]) * simd_quatf(angle: angles.x, axis: [1, 0, 0])
            * simd_quatf(angle: angles.z, axis: [0, 0, 1])
        let projection = Float(picture.projection) * Self.stretch * Self.halfLines
        let away = simd_normalize(SIMD3<Float>(thing.light.direction))
        let near = 1 - sin((position.z + Self.brightDepth) / Self.dimming / Self.turn * 2 * .pi)
        let color = SIMD3<Float>(thing.light.color) / Self.white * near, ambient = Float(picture.ambient) / Self.one

        return stride(from: 0, to: model.corners.count, by: 3).compactMap { start in
            let points = (0..<3).map {
                turn.act(model.corners[start + $0].position * scale) + position + [0, 0, Self.distance]
            }
            guard points.allSatisfy({ $0.z > 0 }) else { return nil }

            let flat = points.map { SIMD2($0.x, $0.y) * projection / $0.z }
            // The console leaves out what shows its back.
            guard simd_cross(flat[1] - flat[0], flat[2] - flat[0]).z > 0 else { return nil }

            let corners = (0..<3).map { index -> ScreenCanvas.Corner in
                let corner = model.corners[start + index]
                let lit = max(0, -simd_dot(turn.act(corner.normal), away)) * color + ambient
                let shade = simd_min(lit * ScreenCanvas.Corner.neutral, SIMD3(repeating: Self.white))
                return ScreenCanvas.Corner(
                    point: flat[index], color: shade,
                    texel: corner.uv * SIMD2(Float(model.picture.width), Float(model.picture.height)))
            }
            return Face(corners: corners, depth: points.map(\.z).reduce(0, +), picture: model.picture)
        }
    }

    private func model(of thing: ThingPicture.Thing) -> Model? {
        let key = Key(file: thing.file, part: thing.part)
        if let model = models[key] { return model }

        models[key] = load(thing).map {
            Model(corners: $0.corners, picture: ScreenCanvas.Texture($0.picture))
        }
        return models[key]
    }
}
