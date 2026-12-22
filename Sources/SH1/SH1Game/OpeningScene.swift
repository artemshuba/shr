import SHCore
import SH1Assets
import Foundation
import simd

/// MAP0_S00, between the wake-up movie and the first player-controlled step.
package struct OpeningScene: Sendable {
    private let track: OpeningTrack
    private var timeline: Timeline
    private var time: Double { timeline.time }
    private var frame: Float { timeline.frame }

    init(_ track: OpeningTrack) {
        self.track = track
        timeline = Timeline(segments: [
            .init(start: 0, firstFrame: 0, rate: 10),
            .init(start: 2.2, firstFrame: 22, rate: 8),
            .init(start: 2.7, firstFrame: 26, rate: 4)
        ], lastFrame: track.keys.count - 1, duration: 19.7)
    }

    /// The final camera key holds through the last line and the pause after it.
    mutating func advance(_ dt: Double) -> Bool {
        timeline.advance(dt)
    }

    var holding: Bool { time >= 14.2 }

    package var subtitle: String? {
        switch time {
        case 2.7..<5.2: "Cheryl. Where could you be?"
        case 6..<7.5: "It's strange..."
        case 7.5..<9.5: "It's quiet. Too quiet."
        case 9.5..<12.5: "This place is like a ghost town."
        case 15.7..<18.7: "Cheryl."
        default: nil
        }
    }

    private var key: OpeningTrack.Key {
        let f = frame, i = Int(f), t = f - Float(i)
        let a = track.keys[i], b = track.keys[min(i+1, track.keys.count - 1)]
        let rotation = b.yaw - a.yaw
        return OpeningTrack.Key(position: a.position + (b.position-a.position)*t,
                                eye: a.eye + (b.eye-a.eye)*t,
                                target: a.target + (b.target-a.target)*t,
                                yaw: a.yaw + atan2(sin(rotation), cos(rotation))*t,
                                projection: a.projection + (b.projection-a.projection)*t)
    }

    var camera: CameraPose {
        let k = key, view = k.target - k.eye
        return CameraPose(position: k.eye, yaw: atan2(view.x, -view.z),
                          pitch: atan2(-view.y, hypot(view.x, view.z)))
    }

    // Adapt the PS1 projection distance to a vertical field of view.
    package var fov: Float { PALCamera.fov(projection: key.projection) }

    func actor(_ player: TownPlayer) -> TownPlayer {
        var result = player
        let walk = TownPlayer.Action.walk.animation.frames
        let search = OpeningTrack.searchFrames
        // Keep breathing during the last camera hold and carry that exact
        // pose into gameplay when the subtitles end.
        if holding {
            let blend = min(1, Float(time - 14.2) / 0.4)
            if blend == 1 { return player }
            result.stageOpening(key, sample: player.sample, from: PoseSample(frame: search.upperBound), blend: blend)
            return result
        }
        let f = frame
        let range = f < 22 ? walk : search
        let value = Float(range.lowerBound) + (f < 22 ? f : max(0, f - 26))
        let index = min(Int(value), range.upperBound)
        let sample = PoseSample(frame: index, next: min(index+1, range.upperBound),
                                fraction: value - Float(index))
        let blend = f >= 22 && f < 26 ? (f-22)/4 : 1
        result.stageOpening(key, sample: sample, from: blend < 1 ? PoseSample(frame: walk.upperBound) : nil,
                            blend: blend)
        return result
    }
}
