import SH1Assets
import SH1Game
import simd

/// Draws what a scene puts in the place of the world and what is more than one picture of the disc.
@MainActor
package final class ScenePainter {
    /// A file in the colors of one of its palettes.
    private struct Part: Hashable { let file, palette: Int }

    private static let size = SIMD2<Float>(320, 480), middle = size / 2
    /// The rows of the canvas for one of a picture of 320 by 240.
    private static let pictureScale = SIMD2<Float>(1, 2)
    /// What a mark and a picture keep all of their color at.
    private static let fullShade: Float = 128
    /// PaperMap_ExpandingBoxesDraw: the frames follow each other and get darker.
    private static let frames = 5
    /// Q12. A frame needs half of the way, and all of them share the other half.
    private static let one: Float = 4096, half: Float = 2048
    private static let brightestBlue = 128, blueRange = 64

    private let story: MapStory
    private let assets: MenuAssets?
    private var pictures = [Int: ScreenCanvas.Texture]()
    /// The whole files of faces.
    private var parts = [Part: ScreenCanvas.Texture]()
    private var inks = [Int: ScreenCanvas.Texture]()
    private var thingPainter: ThingPainter?

    package init(_ story: MapStory, assets: MenuAssets?) {
        self.story = story
        self.assets = assets
    }

    /// The scene is over, and the next one has pictures of its own.
    package func forget() {
        pictures = [:]
        parts = [:]
        inks = [:]
        thingPainter = nil
    }

    /// - Parameter isFine: Whether the picture has more pixels than the original.
    /// - Returns: Nil for a paper map as it is on the disc.
    package func picture(of picture: StoryPicture, isFine: Bool) -> MenuPainter.Picture? {
        var canvas = ScreenCanvas(rows: MapPainter.rows, scale: isFine ? [4, 2] : [1, 1])
        switch picture.subject {
        case .paperMap: return nil
        case .file(let file): paint(file, share: 1, blend: .opaque, on: &canvas)
        case .blend(let next, let last, let share):
            paint(last, share: 1 - Float(share), blend: .opaque, on: &canvas)
            paint(next, share: Float(share), blend: .add, on: &canvas)
        case .map(let map): paint(map, on: &canvas)
        case .things(let things):
            let painter = thingPainter ?? ThingPainter(load: story.model)
            thingPainter = painter
            painter.paint(things, on: &canvas)
        }
        for face in picture.faces { paint(face, on: &canvas) }
        return MenuPainter.Picture(width: canvas.width, height: canvas.height, rgba: canvas.rgba)
    }

    private func paint(_ face: PictureFace, on canvas: inout ScreenCanvas) {
        guard let texture = part(of: face) else { return }

        let corners = face.corners.map {
            ScreenCanvas.Corner(
                point: SIMD2<Float>($0.point) * Self.pictureScale, color: SIMD3<Float>(face.light),
                texel: SIMD2<Float>($0.texel))
        }
        let blend: ScreenCanvas.Blend =
            switch face.blend {
            case .covers: .opaque
            case .averages: .average
            case .adds: .add
            case .subtracts: .subtract
            }
        canvas.quad(corners, texture: texture, blend: blend)
    }

    /// Screen_BackgroundImgTransition
    private func paint(_ file: Int, share: Float, blend: ScreenCanvas.Blend, on canvas: inout ScreenCanvas) {
        guard let picture = texture(of: file) else { return }

        canvas.draw(
            picture, at: -Self.middle, size: Self.size, from: .zero,
            extent: SIMD2(Float(picture.width), Float(picture.height)), shade: SIMD3(repeating: share), blend: blend)
    }

    private func paint(_ map: SceneMap, on canvas: inout ScreenCanvas) {
        if let paper = texture(of: map.file) { MapPainter.paint(paper, view: map.view, on: &canvas) }
        for marks in map.marks {
            guard let ink = ink(of: marks.map) else { continue }

            MapPainter.paint(
                marks.marks, ink: ink, view: marks.view, shade: Float(marks.shade) / Self.fullShade, on: &canvas)
        }
        MapPainter.paintLowerBar(on: &canvas)
        if let harry = map.harry { MapPainter.paint(harry, view: map.view, on: &canvas) }
        if let frames = map.frames { paint(frames, on: &canvas) }
    }

    /// PaperMap_ExpandingBoxesDraw
    private func paint(_ frames: SceneMap.Frames, on canvas: inout ScreenCanvas) {
        let progress = Float(frames.progress)
        // The chip draws the first frame last.
        for index in (0..<Self.frames).reversed() {
            let start = Float(index) * Self.half / Float(Self.frames)
            let way = progress > 0 ? simd_clamp((progress - start) / Self.half, 0, 1) : -progress / Self.one
            let low = Self.mix(frames.from.origin, frames.to.origin, way)
            let high = low &+ Self.mix(frames.from.size, frames.to.size, way)
            let blue = SIMD3<Float>(0, 0, Float(Self.brightestBlue - index * Self.blueRange / Self.frames))
            // Every line is two half lines wide.
            for wider in 0...1 {
                let corners: [SIMD2<Int>] = [
                    [low.x, low.y - wider], [high.x, low.y - wider], [high.x, high.y + wider], [low.x, high.y + wider],
                ]
                for side in 0..<4 { canvas.line(from: corners[side], to: corners[(side + 1) % 4], blue, blue) }
            }
        }
    }

    private static func mix(_ start: SIMD2<Int>, _ end: SIMD2<Int>, _ way: Float) -> SIMD2<Int> {
        let place = SIMD2<Float>(start) * (1 - way) + SIMD2<Float>(end) * way
        return SIMD2(Int(place.x.rounded(.down)), Int(place.y.rounded(.down)))
    }

    private func texture(of file: Int) -> ScreenCanvas.Texture? {
        if let texture = pictures[file] { return texture }

        pictures[file] = story.screen(file).map(ScreenCanvas.Texture.init)
        return pictures[file]
    }

    private func part(of face: PictureFace) -> ScreenCanvas.Texture? {
        let part = Part(file: face.file, palette: face.palette)
        if let texture = parts[part] { return texture }

        parts[part] = story.picture(part.file, palette: part.palette).map(ScreenCanvas.Texture.init)
        return parts[part]
    }

    private func ink(of map: Int) -> ScreenCanvas.Texture? {
        if let ink = inks[map] { return ink }

        inks[map] = assets?.marks(on: map).map(ScreenCanvas.Texture.init)
        return inks[map]
    }
}
