import SHCore
import SH1Assets
import Foundation
import simd

/// MAP0_S00, MapEvent_CutsceneOpening. All times and the DMS cursor are Q12.
/// The caller supplies the callback delta restored by SysState_EventCallback_Update.
struct OpeningSequence: Sendable {
    enum Animation: Int, Sendable { case walk = 53, search = 74 }
    enum Effect: Equatable, Sendable {
        case none, start, loadCheryl, exit(skipped: Bool)
    }

    private(set) var steps = EventSteps()
    private(set) var cursor: Int?
    private(set) var animation: Animation?
    private(set) var finished = false
    var allowsSkip: Bool { (3...12).contains(steps.main) }
    var messageID: Int? {
        // PAL MAP_MSG adds one to authored indices 15, 16 and 19.
        switch steps.main {
        case 7: 16
        case 9: 17
        case 12: 20
        default: nil
        }
    }

    private mutating func play(delta: Int, rate: Int, until frame: Int, advance: Bool) {
        let limit = frame * 4096
        let next = min(limit, (cursor ?? 0) + delta * rate)
        cursor = next
        if advance && next == limit { steps.increment() }
    }

    mutating func tick(
        raw: Int, effective: Int, chunksReady: Bool,
        messageFinished: Bool = false, skip: Bool = false
    ) -> Effect {
        guard !finished else { return .none }
        let skipping = skip && allowsSkip
        if skipping { steps.reset() }
        var effect = Effect.none
        switch steps.main {
        case 0:
            effect = .start
            steps.increment()
            fallthrough
        case 1:
            if chunksReady { steps.increment() }
        case 2:
            cursor = 0
            steps.increment()
            effect = .loadCheryl
        case 3:
            animation = .walk
            steps.increment()
            fallthrough
        case 4:
            play(delta: effective, rate: 10, until: 22, advance: true)
        case 5:
            animation = .search
            steps.increment()
            fallthrough
        case 6:
            play(delta: effective, rate: 8, until: 26, advance: true)
        case 7, 9:
            play(delta: effective, rate: 4, until: 72, advance: false)
            if messageFinished { steps.increment() }
        case 8:
            play(delta: effective, rate: 4, until: 72, advance: false)
            steps.wait(3276, raw: raw)  // Q12(0.8), truncated by TO_FIXED
        case 10:
            play(delta: effective, rate: 4, until: 72, advance: true)
        case 11:
            steps.wait(6144, raw: raw)
        case 12:
            if messageFinished { steps.increment() }
        case 13:
            steps.wait(4096, raw: raw)
        default:
            finished = true
            cursor = nil
            effect = .exit(skipped: skipping)
        }
        return effect
    }
}

package struct OpeningScene: Sendable {
    private let track: OpeningTrack
    private var dialogue: Dialogue?
    private var hold = 0
    private var walk = HarryWalk()
    private(set) var footstep = false
    private(set) var sequence = OpeningSequence()
    // The last sampled transform survives the callback clearing its timer.
    private var frame: Float = 0
    var holding: Bool { frame >= Float(track.keys.count - 1) }
    package var subtitle: String? { dialogue?.text }
    var rollout: TextRollout? { dialogue?.rollout }

    init(_ track: OpeningTrack) { self.track = track }

    mutating func completeLine() { dialogue?.complete() }

    mutating func tick(raw: Int, effective: Int, skip: Bool) -> OpeningSequence.Effect {
        var completed = false
        if let id = sequence.messageID, !skip {
            if dialogue == nil {
                dialogue = Dialogue(id: id)
            } else if dialogue?.poll(raw: raw, messages: track.messages) == true {
                completed = true
                dialogue = nil
            }
        }
        // Location loads OPEN.DMS and the street chunks before creating World.
        let result = sequence.tick(
            raw: raw, effective: effective, chunksReady: true,
            messageFinished: completed, skip: skip)
        footstep = !sequence.finished && sequence.animation == .walk && walk.tick(effective: effective)
        if let cursor = sequence.cursor {
            if holding { hold += effective }
            frame = Float(cursor) / 4096
        }
        return result
    }

    var key: OpeningTrack.Key {
        let f = frame, i = Int(f), t = f - Float(i)
        let a = track.keys[i], b = track.keys[min(i + 1, track.keys.count - 1)]
        let rotation = b.yaw - a.yaw
        return OpeningTrack.Key(
            position: a.position + (b.position - a.position) * t,
            eye: a.eye + (b.eye - a.eye) * t,
            target: a.target + (b.target - a.target) * t,
            yaw: a.yaw + atan2(sin(rotation), cos(rotation)) * t,
            projection: a.projection + (b.projection - a.projection) * t)
    }

    var camera: CameraPose {
        let k = key, view = k.target - k.eye
        return CameraPose(
            position: k.eye, yaw: atan2(view.x, -view.z),
            pitch: atan2(-view.y, hypot(view.x, view.z)))
    }

    // Adapt the PS1 projection distance to a vertical field of view.
    package var fov: Float { PALCamera.fov(projection: key.projection) }

    func actor(_ player: TownPlayer) -> TownPlayer {
        var result = player
        let search = OpeningTrack.searchFrames
        // Keep breathing during the last camera hold and carry that exact
        // pose into gameplay when the subtitles end.
        if holding {
            let blend = min(1, Float(hold) / (4096 * 0.4))
            if blend == 1 { return player }
            result.stageOpening(key, sample: player.sample, from: PoseSample(frame: search.upperBound), blend: blend)
            return result
        }
        guard sequence.animation == .search else {
            result.stageOpening(key, sample: walk.sample, from: nil, blend: 1)
            return result
        }
        let value = Float(search.lowerBound) + max(0, frame - 26)
        let index = min(Int(value), search.upperBound)
        let sample = PoseSample(
            frame: index, next: min(index + 1, search.upperBound),
            fraction: value - Float(index))
        let blend = min(1, (frame - 22) / 4)
        result.stageOpening(key, sample: sample, from: blend < 1 ? walk.sample : nil, blend: blend)
        return result
    }
}
