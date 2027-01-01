import Foundation
import SH1Assets
import SH1Game
import SHCore
import simd

/// Draws ``LoadingRun``, with a trail behind Harry in the style of the original.
package struct RunPainter: Sendable {
    /// One of his models with the thing in his hand.
    private struct Model {
        let corners: [CharacterSkin.Corner]
        let texture: ScreenCanvas.Texture

        /// - Parameter variants: The interchangeable parts that show.
        init(_ model: CharacterModel, variants: Set<Int>) {
            corners = model.skin.parts.filter { $0.variant.map(variants.contains) ?? true }.flatMap(\.corners)
            texture = ScreenCanvas.Texture(
                width: model.atlas.atlasWidth, height: model.atlas.atlasHeight, rgba: model.atlas.unpacked())
        }
    }

    private struct Face {
        let corners: [ScreenCanvas.Corner]
        let depth: Float
        let model: Int
    }

    /// The columns of the picture that Harry and his weapon can reach. The others stay black.
    package static let columns = 192
    /// What an 8-bit color loses with a level of the console.
    private static let level = 255.0 / 31
    private static let white = 255.0
    /// Pixels for one of the original in a fine picture.
    private static let fineScale = 4

    private let hero: CharacterModel
    private let hands: Set<Int>
    private let models: [Model]
    private let style: RunStyle
    private var canvas: ScreenCanvas
    /// What the trail has still to lose, of an 8-bit color.
    private var loss = 0.0

    /// - Parameters:
    ///   - weapon: What he holds, with its model.
    ///   - isFine: Whether the picture has more pixels than the original.
    package init(
        hero: CharacterModel, weapon: (kind: Weapon, model: CharacterModel)?, isFine: Bool, style: RunStyle = RunStyle()
    ) {
        self.hero = hero
        self.style = style
        hands = LoadingRun.hands(with: weapon?.kind)
        models = [Model(hero, variants: hands)] + (weapon.map { [Model($0.model, variants: [])] } ?? [])
        canvas = ScreenCanvas(
            columns: Self.columns, rows: LoadingRun.rows,
            scale: SIMD2(repeating: isFine ? Self.fineScale : 1))
    }

    package var picture: MenuPainter.Picture {
        MenuPainter.Picture(width: canvas.width, height: canvas.height, rgba: canvas.rgba)
    }

    /// The pictures in which the last one goes away after the run, 1/``LoadingRun/trailLevels`` s each. The last of them
    /// is black.
    package var farewell: [MenuPainter.Picture] {
        var rest = self, pictures = [MenuPainter.Picture]()
        while !rest.canvas.isBlack {
            rest.fade(by: Self.level)
            pictures.append(rest.picture)
        }
        return pictures
    }

    /// - Parameter seconds: Since the last picture.
    package mutating func paint(_ run: LoadingRun, after seconds: Double) {
        fade(by: style.hasTrail ? seconds * LoadingRun.trailLevels * Self.level : Self.white)

        let pose = hero.pose(sample: run.sample, hands: hands)
        let faces = models.indices.flatMap { faces(of: $0, in: pose) }
            .sorted { $0.depth > $1.depth }
        canvas.triangles(faces.map { ($0.corners, $0.model) }, textures: models.map(\.texture))

        // The black lies over the whole picture, and the next one begins with what it has left.
        canvas.darken(by: UInt8(run.blackness * Self.white))
    }

    private mutating func fade(by amount: Double) {
        loss += amount
        let whole = min(loss.rounded(.down), Self.white)
        loss -= whole
        canvas.darken(by: UInt8(whole))
    }

    private func faces(of index: Int, in pose: CharacterPose) -> [Face] {
        let model = models[index], size = SIMD2(Float(model.texture.width), Float(model.texture.height))
        return stride(from: 0, to: model.corners.count, by: 3).map { start in
            let corners = model.corners[start..<start + 3]
            let places = corners.map { corner in
                let point = pose.joints[corner.joint] * SIMD4(corner.point, 1)
                return LoadingRun.place(of: [point.x, point.y, point.z], height: hero.rootHeight)
            }
            return Face(
                corners: zip(corners, places).map { corner, place in
                    ScreenCanvas.Corner(
                        point: place.point, color: SIMD3(repeating: LoadingRun.light), texel: corner.uv * size)
                },
                depth: places.reduce(0) { $0 + $1.depth }, model: index)
        }
    }
}
