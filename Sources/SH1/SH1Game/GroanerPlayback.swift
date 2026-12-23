import SHCore
import SH1Assets

/// The animation controller has its own status. During a blend the
/// skeleton uses two keys while control and footstep checks use the
/// closer key. The collision routine runs after a possible status link.
struct GroanerPlayback: Sendable {
    // The jump speeds up to 30 keys/s at the first key of the landing phase.
    static let landingKey = 226

    private(set) var motion = GroanerMotion.idle
    private(set) var linking = false
    private(set) var relative = 0
    private(set) var alpha = 0
    private var time = 191 * 4096
    private var source = 191
    private(set) var rows = GroanerCollision.Rows.active(191, fraction: 0)

    var key: Int { time >> 12 }
    var sample: PoseSample {
        let track = motion.track
        if linking {
            return PoseSample(frame: source, next: track.keys.lowerBound, fraction: Float(alpha) / 4096)
        }
        let next = key < track.keys.upperBound ? key + 1 : (track.next == nil ? track.keys.lowerBound : key)
        return PoseSample(frame: key, next: next, fraction: Float(time & 4095) / 4096)
    }

    mutating func begin(_ next: GroanerMotion, relative: Int? = nil, direct: Bool = false) {
        if let relative { self.relative = relative }
        motion = next
        linking = !direct
        if direct {
            source = next.track.keys.lowerBound
            time = source * 4096
            rows = .sample(next, key: source, fraction: 0)
            alpha = 0
        }
    }

    mutating func advance(delta: Int, stride: Int, alerted: Bool = true) {
        guard delta > 0 else { return }
        let track = motion.track
        let first = track.keys.lowerBound
        if linking {
            alpha += track.blendRate * delta
            time = (alpha >= 2048 ? first : source) * 4096
            if alpha >= 4096 {
                source = first
                alpha = 0
                linking = false
            }
        } else {
            // Groaner_AnimUpdate computes variable rates before dispatch.
            let rate: Int =
                switch motion {
                case .run: stride
                case .jump: (key < Self.landingKey ? 24 : 30) * 4096
                case .fallFront: alerted ? 32 * 4096 : 105472
                case .fallRight, .fallLeft: alerted ? 30 * 4096 : 92160
                default: track.rate
                }
            time += (rate * delta) >> 12
            if let next = track.next {
                let end = track.keys.upperBound * 4096
                if time >= end {
                    time = end
                    begin(next)
                }
            } else {
                let span = track.keys.count * 4096
                time = first * 4096 + (time - first * 4096) % span
                if time < first * 4096 { time += span }
            }
            source = key
        }
        if linking {
            if let link = GroanerCollision.Rows.link(motion, relative: relative, alpha: alpha) {
                rows = link
            }
        } else {
            rows = .sample(motion, key: key, fraction: time & 4095)
            switch motion {
            case .idle: relative = key - 191
            case .recoilFront: relative = 5
            case .recoilRight: relative = 13
            case .recoilLeft: relative = 25
            default: break
            }
        }
    }
}
