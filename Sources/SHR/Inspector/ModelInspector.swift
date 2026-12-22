import DiscKit
import Observation
import SHRGame
import SHRRendering

struct Clip: Identifiable {
    let id: String
    let range: ClosedRange<Int>
    let fps: Int

    init(_ name: String, _ range: ClosedRange<Int>, _ fps: Int) {
        id = name
        self.range = range
        self.fps = fps
    }

    init(_ name: String, _ action: TownPlayer.Action) {
        let animation = action.animation
        self.init(name, animation.frames, Int(animation.fps))
    }

    static let hero = [
        Clip("Walk", .walk), Clip("Run", .run), Clip("Walk backwards", .back),
        Clip("Step left", .stepLeft), Clip("Step right", .stepRight),
        Clip("Run left", .runLeft), Clip("Run right", .runRight),
        Clip("Turn left", .turnLeft), Clip("Turn right", .turnRight),
        Clip("Look around", 248...320, 7), Clip("Idle", .idle), Clip("Catch breath", 543...567, 15)
    ]
}

@MainActor @Observable
final class ModelInspector {
    private(set) var model: CharacterModel
    let stage: Stage
    var playing = false {
        didSet { if playing && !oldValue { firstTick = true } }
    }
    var smooth = true {
        didSet { refreshPose() }
    }
    @ObservationIgnored private var firstTick = false
    @ObservationIgnored private var cursor = PlaybackCursor(frame: 0)
    private(set) var frame = 0
    var clip = Clip("All frames", 0...1, 20)
    var speed = 1.0
    var showTexture = false
    var yaw: Float = 2.55
    var pitch: Float = 0.045
    var zoom: Float = 1

    var clips: [Clip] {
        var result = [Clip("All frames", 0...(model.frameCount-1), 20)]
        if model.name == "HERO" {
            result += Clip.hero.filter { $0.range.upperBound < model.frameCount }
        }
        return result
    }

    init(model: CharacterModel, stage: Stage) {
        self.model = model
        self.stage = stage
        install(model)
    }

    func install(_ model: CharacterModel) {
        playing = false
        self.model = model
        stage.install(model)
        clip = clips.first(where: { $0.id == "Walk" }) ?? clips[0]
        frame = model.name == "HERO" && model.frameCount > 6 ? 6 : 0
        if ["DOG","DG2"].contains(model.name), model.frameCount > 30 { frame = 30 }
        cursor = PlaybackCursor(frame: frame)
        reset()
    }

    func reset() {
        yaw = 2.55
        pitch = 0.045
        zoom = 1
        refreshPose(fit: true)
        orbit()
    }

    func orbit() {
        stage.orbit(yaw: yaw, pitch: pitch, zoom: zoom)
    }

    private func refreshPose(fit: Bool = false, inTick: Bool = false) {
        let sample = cursor.sample(range: clip.range, smooth: smooth, loopBlend: clip.id != "All frames")
        stage.pose(model, sample: sample, fit: fit, inTick: inTick)
    }

    func tick(seconds: Double) {
        guard playing else { return }
        if firstTick { firstTick = false; return }
        cursor.advance(seconds: seconds, rate: Double(clip.fps) * speed, range: clip.range)
        let changed = frame != cursor.frame
        if changed { frame = cursor.frame }
        if smooth || changed { refreshPose(inTick: true) }
    }

    func seek(_ newFrame: Int) {
        frame = min(clip.range.upperBound, max(clip.range.lowerBound, newFrame))
        cursor = PlaybackCursor(frame: frame)
        refreshPose()
    }

    func step(_ delta: Int) {
        let next = frame + delta
        seek(clip.range.contains(next) ? next : (delta > 0 ? clip.range.lowerBound : clip.range.upperBound))
    }
}
