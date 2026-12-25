import SH1Assets
import SHCore

/// MAP0_S00 callback 13, MapEven_CutsceneAlleyGetsDarker. Harry notices the darkness and lights his lighter.
///
/// At its end the three children take their places in the courtyard, see ``NightmareScene/children(on:assets:)``.
struct LighterScene: Sendable {
    private enum Phase: Sendable {
        case framing, stopping, noticing, darkening, reaching, raising, lighting, commenting, leaving
    }

    /// Set with the last remark. The light flickers from then on.
    static let litFlag = 17
    /// The darkness is complete.
    private static let darkFlag = 16

    /// Weight per second of HARRY_M0S00_ANIM_INFOS[30], and keys per second of the next record.
    private static let blendRate: Float = 10
    private static let keyRate: Float = 15

    private var phase = Phase.framing
    private var steps = EventSteps()
    private var remark, comment: MessageReader
    private var blend = PoseBlend()
    /// Keys since the start of the clip.
    private var played: Float = 0
    /// Whether the last tick started sound 1356.
    private(set) var strikes = false

    var subtitle: String? {
        switch phase {
        case .noticing: remark.subtitle
        case .commenting: comment.subtitle
        default: nil
        }
    }

    var rollout: TextRollout? {
        switch phase {
        case .noticing: remark.rollout
        case .commenting: comment.rollout
        default: nil
        }
    }

    init(_ track: OpeningTrack) {
        remark = MessageReader(track.pages(from: OpeningTrack.darkerMessage).map { StoryPage($0) })
        comment = MessageReader(track.pages(from: OpeningTrack.lighterMessage).map { StoryPage($0) })
    }

    /// Returns true when Harry can move again.
    /// - Parameter isFramed: Whether the borders of the cutscene are fully shown.
    mutating func tick(
        raw: Int, confirm: Bool, isFramed: Bool, player: inout TownPlayer, lighter: inout Lighter,
        events: inout EventDispatcher, collision: TownCollision
    ) -> Bool {
        strikes = false
        let seconds = Float(raw) / 4096
        switch phase {
        case .framing, .stopping, .noticing, .darkening:
            let hasStopped = player.speed == 0
            player.update(seconds, controls: [], running: false, collision: collision)
            wait(
                raw: raw, confirm: confirm, isFramed: isFramed, hasStopped: hasStopped,
                isDark: events.flags.contains(Self.darkFlag))
        case .reaching:
            blend = PoseBlend(from: player.sample, weight: 0)
            phase = .raising
        case .raising:
            raise(seconds, player: &player)
            guard strikes else { return false }

            lighter.ignite()
            phase = .lighting
        case .lighting:
            if lighter.spread(raw: raw) { phase = .commenting }
        case .commenting:
            events.setFlag(Self.litFlag)
            if comment.tick(raw: raw, confirm: confirm) { phase = .leaving }
        case .leaving:
            player.carryLighter()
            return true
        }

        return false
    }

    /// The steps before Harry reaches for the lighter.
    private mutating func wait(raw: Int, confirm: Bool, isFramed: Bool, hasStopped: Bool, isDark: Bool) {
        switch phase {
        case .framing:
            if isFramed { phase = .stopping }
        case .stopping:
            if hasStopped { steps.increment() } else { steps.wait(MessageScene.stopLimit, raw: raw) }
            if steps.main > 0 { phase = .noticing }
        case .noticing:
            if remark.tick(raw: raw, confirm: confirm) { phase = .darkening }
        default:
            if isDark { phase = .reaching }
        }
    }

    /// Blends into the first key, then plays the clip once. PlayerState_Unk84.
    private mutating func raise(_ seconds: Float, player: inout TownPlayer) {
        let frames = OpeningTrack.lighterFrames
        if blend.weight < 1 {
            blend.advance(by: seconds * Self.blendRate)
        } else {
            played = min(played + seconds * Self.keyRate, Float(frames.count - 1))
            strikes = played == Float(frames.count - 1)
        }

        let key = frames.lowerBound + Int(played)
        player.hold(
            PoseSample(frame: key, next: min(key + 1, frames.upperBound), fraction: played - Float(Int(played))),
            blend: blend)
    }
}
