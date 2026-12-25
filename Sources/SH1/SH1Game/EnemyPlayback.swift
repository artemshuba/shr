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

    /// Starts a motion at one of its keys without a blend. The pose follows with the next step.
    mutating func start(_ next: Motion, time: Int) {
        motion = next
        active = true
        seek(time)
    }

    mutating func seek(_ time: Int) {
        self.time = time
        key = time >> 12
    }

    /// Takes the time of another playback and the key that it reports, which can lag behind during a blend.
    mutating func follow(_ other: Self) {
        time = other.time
        key = other.key
    }

    // Anim_BlendLinear / Anim_PlayOnce / Anim_PlayLoop. A link can
    // be interrupted before its alpha is reset by a completed blend.
    /// - Parameters:
    ///   - entry: The key that the blend leads to, or nil for the first one.
    ///   - loops: Whether a motion that nothing follows starts again. Otherwise it stays on its last pose.
    mutating func tick(
        delta: Int, rate: Int, keys: ClosedRange<Int>, entry: Int? = nil, following: Motion?, loops: Bool = true
    ) {
        let start = keys.lowerBound, end = keys.upperBound, entry = entry ?? start
        let step = (rate * delta) >> 12
        if !active {
            alpha += step
            time = (alpha >= 2048 ? entry : key) << 12
            if alpha >= 4096 {
                key = entry
                active = true
                alpha = 0
            }
            sample = PoseSample(frame: key, next: entry, fraction: Float(alpha) / 4096)
            return
        }

        time += step
        let next: Int
        if following != nil || !loops {
            if step != 0 && (time >= end << 12 || time <= start << 12) {
                time = min(end << 12, max(start << 12, time))
                if let following { link(following) }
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
        self.init(starting: motion, keys: track.keys, loops: track.loops, key: key, fraction: fraction)
    }

    /// - Parameter rate: What an active motion plays at instead of its own rate, Q12 keys a second.
    mutating func advance(delta: Int, tracks: EnemyTracks<Motion>, rate: Int? = nil) {
        let row = tracks[motion]
        tick(
            delta: delta, rate: active ? rate ?? row.rate : row.link, keys: row.keys, entry: row.entry,
            following: row.next, loops: row.loops)
    }
}
