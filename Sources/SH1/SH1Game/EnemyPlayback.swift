import SHCore
import SH1Assets

/// The animation's reported key is also used by attacks and sound gates.
/// During a blend, time switches halfway through but the key changes at the end.
struct EnemyPlayback<Motion: Sendable>: Sendable {
    private(set) var motion: Motion
    private(set) var active: Bool
    private(set) var time: Int
    private(set) var key: Int
    private(set) var alpha = 0
    private(set) var sample: PoseSample

    var frame: Int { time >> 12 }

    init(starting motion: Motion, keys: ClosedRange<Int>, loops: Bool, key: Int?, fraction: Int) {
        let start = key ?? keys.lowerBound
        self.motion = motion
        self.key = start
        active = true
        time = (start << 12) + fraction
        sample = PoseSample(
            frame: start, next: start == keys.upperBound && loops ? keys.lowerBound : start + 1,
            fraction: Float(fraction) / 4096)
    }

    // A fatal re-hit can select a different row over the same keys
    // without restarting the current leg of the animation.
    mutating func redirect(_ next: Motion) {
        motion = next
    }

    // The JACK controller sometimes rewrites status and time after
    // playback. Keep the rendered sample and the reported key intact.
    mutating func resume(_ next: Motion, time: Int) {
        motion = next
        active = true
        self.time = time
    }

    mutating func link(_ next: Motion) {
        motion = next
        active = false
    }

    // Anim_BlendLinear / Anim_PlayOnce / Anim_PlayLoop. A link can
    // be interrupted before its alpha is reset by a completed blend.
    mutating func tick(delta: Int, rate: Int, keys: ClosedRange<Int>, following: Motion?) {
        let start = keys.lowerBound, end = keys.upperBound
        let step = (rate * delta) >> 12
        if !active {
            alpha += step
            time = (alpha >= 2048 ? start : key) << 12
            if alpha >= 4096 {
                key = start
                active = true
                alpha = 0
            }
            sample = PoseSample(frame: key, next: start, fraction: Float(alpha) / 4096)
            return
        }

        time += step
        let next: Int
        if let following {
            if step != 0 && (time >= end << 12 || time <= start << 12) {
                time = min(end << 12, max(start << 12, time))
                link(following)
            }
            key = time >> 12
            next = key + 1
        } else {
            let span = keys.count << 12
            let offset = (time - (start << 12)) % span
            time = (start << 12) + (offset < 0 ? offset + span : offset)
            key = time >> 12
            next = key == end ? start : key + 1
        }
        alpha = 0
        sample = PoseSample(frame: key, next: next, fraction: Float(time & 4095) / 4096)
    }
}

extension EnemyPlayback where Motion: RawRepresentable & CaseIterable, Motion.RawValue == Int {
    init(_ motion: Motion, tracks: EnemyTracks<Motion>, key: Int? = nil, fraction: Int = 0) {
        let track = tracks[motion]
        self.init(starting: motion, keys: track.keys, loops: track.next == nil, key: key, fraction: fraction)
    }

    mutating func advance(delta: Int, tracks: EnemyTracks<Motion>) {
        let row = tracks[motion]
        tick(delta: delta, rate: active ? row.rate : row.link, keys: row.keys, following: row.next)
    }
}
