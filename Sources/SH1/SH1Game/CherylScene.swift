import Foundation
import SHCore
import SH1Assets
import simd

/// Chara_Spawn on both OPEN exits. SRL uses positive angles toward +X
/// from the original +Z axis, which in the renderer points toward −Z.
package struct OpeningCheryl: Sendable {
    package private(set) var position: SIMD3<Float>
    private var heading = -1280
    package var yaw: Float { Float(heading) * .pi / 2048 }

    enum Motion {
        case idle, walk, run

        // MAP0_S00 CHERYL_ANIM_INFOS[3,5,7]. Cheryl_AnimUpdate
        // replaces the walk and run rates using the current speed.
        var range: ClosedRange<Int> {
            switch self {
            case .idle: 0...5
            case .walk: 6...32
            case .run: 34...55
            }
        }
    }

    package private(set) var blend = PoseBlend()
    private var motion = Motion.idle
    private var cursor = PlaybackCursor(frame: 0)
    var isRunning: Bool { motion == .run }
    package var sample: PoseSample { cursor.sample(range: motion.range, smooth: true, loopBlend: true) }

    init(collision: TownCollision) {
        let point = SIMD2<Float>(-29.5, -527155 / 4096)
        position = [point.x, collision.ground(point) ?? 0, point.y]
    }

    @discardableResult
    mutating func advance(raw: Int, action: Motion = .idle, speed: Int = 0) -> Bool {
        if action != motion {
            blend = PoseBlend(from: sample, weight: 0)
            motion = action
            cursor = PlaybackCursor(frame: action.range.lowerBound)
        }
        // The three entering clips use Anim_BlendLinear at Q12(5).
        if blend.previous != nil {
            blend.advance(by: Float(raw * 5) / 4096)
            return false
        }
        let rate: Double =
            switch motion {
            case .idle: 5
            case .walk: Double(speed == 0 ? 30 * 4096 : (speed * 123699) >> 12) / 4096
            case .run: Double(speed > 6144 ? 114277 : (speed * 76185) >> 12) / 4096
            }
        let old = cursor.frame
        cursor.advance(seconds: Double(raw) / 4096, rate: rate, range: motion.range)
        let keys = motion == .run ? (42, 53) : (16, 28)
        return (old < keys.0 && cursor.frame >= keys.0) || (old < keys.1 && cursor.frame >= keys.1)
    }

    // Chara_PathWaypointExecute, for the single-waypoint legs of the sighting and pursuit.
    // The timer in step 3 continues into step 4 without resetting this path.
    private enum Phase { case start, acquire, turn, begin, measure, travel, align, finishTurn, done }
    private var phase = Phase.start
    private var goal = 0
    private var turning = 0
    private var moving = false

    mutating func follow(running: Bool, raw: Int, collision: TownCollision) -> (done: Bool, step: Bool) {
        follow(
            to: running ? [-35, -120] : [-36, -119.5], heading: running ? -1536 : -1280,
            speed: running ? 7372 : 2252, running: running, raw: raw, collision: collision)
    }

    mutating func place(at point: SIMD2<Float>, heading: Int, collision: TownCollision) {
        position = [point.x, collision.ground(point) ?? 0, point.y]
        self.heading = heading
        phase = .start
        moving = false
        turning = 0
    }

    mutating func follow(
        to target: SIMD2<Float>, heading end: Int, speed requested: Int,
        running: Bool = true, raw: Int, collision: TownCollision
    ) -> (done: Bool, step: Bool) {
        let delta = target - SIMD2(position.x, position.z)
        let bearing = Int((Double(delta.yaw) * 2048 / .pi).rounded())
        let q = SIMD2(floor(delta.x * 256), floor(-delta.y * 256))
        let distance = Int(simd_length(q))
        func difference(_ to: Int, _ from: Int) -> Int { ((to - from + 2048) & 4095) - 2048 }
        var done = false
        switch phase {
        case .start:
            phase = .acquire
        case .acquire, .turn, .align, .finishTurn:
            let final = phase == .align || phase == .finishTurn
            if phase == .acquire || phase == .align {
                goal = final ? end : bearing
                turning = difference(goal, heading).signum()
            }
            if abs(difference(goal, heading)) < 64 {
                heading = goal
                turning = 0
                phase = final ? .done : .begin
            } else {
                moving = false
                phase = final ? .finishTurn : .turn
            }
        case .begin:
            moving = distance >= 38
            phase = moving ? .measure : .done
        case .measure:
            phase = .travel
        case .travel:
            let diff = difference(bearing, heading)
            let limit = raw * (diff < 512 ? 32 : 256) / 136
            heading += abs(diff) < 64 ? diff : diff.signum() * limit
            if distance < (running ? 76 : 38) { phase = .align }
        case .done:
            moving = false
            phase = .start
            done = true
        }
        heading += (turning * 7 * raw) >> 4
        let speed = moving ? requested : 0
        if moving {
            let stride = Float((speed * raw) >> 12)
            position.x += floor(stride * sin(yaw)) / 4096
            position.z -= floor(stride * cos(yaw)) / 4096
            position.y = collision.ground([position.x, position.z]) ?? position.y
        }
        let action: Motion = moving ? (running ? .run : .walk) : (turning == 0 ? .idle : .walk)
        return (done, advance(raw: raw, action: action, speed: speed))
    }
}

/// MAP0_S00 MapEvent_CutsceneCherylSpotted. Camera commands use the step
/// and actor positions at callback entry, before either actor advances.
struct CherylScene: Sendable {
    /// "Cheryl? Is that you? Cheryl!", the first of three lines, each with its voice.
    private static let firstLine = 22

    private var speech: SceneSpeech
    private var elapsed = 0
    private var run: FootstepMotion?
    private(set) var steps = EventSteps()
    /// What the camera does on this tick.
    private(set) var command: CameraCommand?
    private var hasReleased = false
    private(set) var cheryl: OpeningCheryl
    private(set) var footstep = false
    /// The voice that this tick asks for, and whether it ends the last one first.
    private(set) var voice: Int?
    private(set) var stopsVoice = false
    var subtitle: String? { speech.subtitle }
    var rollout: TextRollout? { speech.rollout }

    init(track: OpeningTrack, cheryl: OpeningCheryl) {
        speech = SceneSpeech(track.messages, first: OpeningTrack.firstMessage)
        self.cheryl = cheryl
        frameCamera(0)
    }

    private mutating func frameCamera(_ raw: Int) {
        guard steps.main < 7 else {
            command = .release(cuts: !hasReleased)
            hasReleased = true
            return
        }

        if steps.main == 1 || steps.main == 2 { elapsed = 0 }
        if steps.main >= 4 { elapsed = min(5 * 4096, elapsed + raw) }
        func tween(_ target: Int) -> Int { target * elapsed / (5 * 4096) }
        let eye =
            SIMD3<Float>(
                Float(-22 * 4096 - tween(16384)), Float(9830 + tween(-6144)),
                Float(-532889 + tween(16384))) / 4096
        command = .shot(eye: eye, target: cheryl.position + [0, 1, 0], cuts: steps.main == 0)
    }

    mutating func completeLine() { speech.completeLine() }

    /// - Parameter voices: What the voices do. Nil for a host that does not wait for them.
    mutating func tick(
        raw: Int, seconds: Double, voices: VoiceStream.State?, player: inout TownPlayer, collision: TownCollision
    ) -> Bool {
        speech.voice = voices
        frameCamera(raw)
        voice = nil
        stopsVoice = false
        footstep = false
        let step = steps.main
        if step != 3 && step != 4 && step != 10 { cheryl.advance(raw: raw) }
        if step != 5 && step != 6 {
            player.stage(.idle, seconds: Float(seconds), collision: collision)
        }
        switch step {
        case 0:
            // All opening chunks, including the temporary preload at (-40,127),
            // are already resident. The original restores Harry immediately.
            steps.increment()
        case 1, 2, 8, 11:
            if step == 1 { steps.increment() }  // weather init falls through
            let index = step <= 2 ? 0 : (step == 8 ? 1 : 2)
            let line = speech.say(Self.firstLine + index, raw: raw)
            voice = line.voice.map { $0 - Self.firstLine }
            stopsVoice = line.stopsVoice
            if line.isOver { steps.increment() }
        case 3, 4, 10:
            let result = cheryl.follow(running: step != 10, raw: raw, collision: collision)
            footstep = result.step
            if result.done { steps.increment() }
            if step == 3 { steps.wait(6144, raw: raw) }
        case 5:
            player.place(at: [-26, -127], facing: -3 * .pi / 4, collision: collision)
            run = FootstepMotion(route: [[-29, -125]], player: player, finalHeading: -1536)
            run?.faceRoute()
            steps.increment()
            fallthrough  // Begin the player path on the warp tick.
        case 6:
            if run?.advance(seconds, player: &player, collision: collision) == true {
                if steps.substep == 0 {
                    run?.begin()
                    steps.increment(.substep)
                } else {
                    player.place(at: player.groundPosition, facing: player.yaw, collision: collision, blendToIdle: true)
                    steps.increment()
                }
            }
        case 7, 9:
            // Chunks ready / second waypoint installed.
            steps.increment()
        default:
            return true
        }
        return false
    }
}
