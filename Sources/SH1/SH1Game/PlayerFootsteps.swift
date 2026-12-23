import SH1Assets

/// Sound and enemy hearing use the same contact. The lower controller
/// chooses the outgoing state before advancing the incoming animation key.
struct PlayerFootsteps: Sendable {
    typealias Motion = PlayerLocomotion.Motion

    private static let runKeys = (first: 31, second: 41)

    static func isRunContact(_ key: Int) -> Bool {
        key == runKeys.first || key == runKeys.second
    }

    struct Frame: Sendable {
        let motion: Motion
        let status, key: Int
        var armed = false

        // Stopping checks the incoming animation status even after the motor
        // has selected a new motion. Only the exhausted link counts here.
        var endsMovement: Bool {
            status == Motion.idle.activeStatus || status == Motion.exhausted.linkStatus
                || status == WeaponTrack.readyStatus
        }
    }

    struct Request: Equatable {
        let cue: CombatCue
        let gain: Int
        let pitch: Int?
        let noise: UInt8

        init(_ cue: CombatCue, _ gain: Int, _ pitch: Int?, _ noise: Int) {
            self.cue = cue
            self.gain = gain
            self.pitch = pitch
            self.noise = UInt8(truncatingIfNeeded: noise)
        }
    }

    private var previous: Motion?
    private var first = false
    private var second = false
    private var moving = false
    private var sfxActive = false
    private(set) var runStepCount = 0

    // The walk-to-run link to key 36 starts after the first footfall.
    mutating func skipFirstContact() { first = true }

    // Player_FootstepSfxGet, MAP0_S00. Floors 2 and 5 belong to other banks.
    static func sound(on material: Int) -> CombatCue {
        switch material {
        case 3: .grass
        case 4: .floor4
        case 6, 10, 11: .metal
        case 8: .floor8
        case 9: .floor9
        default: .concrete
        }
    }

    // Player_FootstepSfxPlay checks keyframe1 first and returns as soon
    // as it fires. The other latch can survive that update, even on wrap.
    private mutating func crossed(_ key: Int, _ a: Int, _ b: Int) -> Bool {
        if key < b {
            second = false
        } else if !second {
            second = true
            return true
        }
        if key < a {
            first = false
        } else if !first {
            first = true
            return true
        }
        return false
    }

    private mutating func contact(_ frame: Frame, grounded: Bool, cue: CombatCue, low: Int, high: Int) -> Request? {
        let k = frame.key
        let a, b, pitch: Int
        var quiet = false
        switch frame.motion {
        case .idle, .exhausted, .turnLeft, .turnRight:
            if moving && frame.endsMovement {
                moving = false
                return Request(cue, 24, low, low + 16)
            }
            if k == 246 && !first {
                first = true
                return Request(cue, 128, high, high + 32)
            }
            quiet = true
            if frame.motion == .turnLeft {
                (a, b, pitch) = (187, 191, low)
            } else if frame.motion == .turnRight {
                (a, b, pitch) = (204, 200, low)
            } else {
                return nil
            }
        case .look: return nil
        case .back:
            moving = true
            (a, b, pitch) = (52, 63, low)
        case .walk:
            moving = true
            (a, b, pitch) = (18, 6, low)
        case .run:
            moving = true
            (a, b, pitch) = (Self.runKeys.first, Self.runKeys.second, high)
        case .stepLeft, .stepRight:
            guard !frame.armed else { return nil }
            moving = true
            quiet = true
            (a, b, pitch) = frame.motion == .stepLeft ? (93, 83, low) : (118, 108, low)
        case .runRight:
            moving = true
            (a, b, pitch) = (145, 139, high)
        case .runLeft:
            moving = true
            (a, b, pitch) = (131, 125, high)
        case .wallRight:
            moving = false
            (a, b, pitch) = (k < 152 ? 151 : 156, 154, high)
        case .wallLeft:
            moving = false
            (a, b, pitch) = (164, k < 162 ? 161 : 166, high)
        case .stopLeft:
            moving = false
            (a, b, pitch) = (k < 323 ? 322 : 327, 324, high)
        case .stopRight:
            moving = false
            (a, b, pitch) = (353, k < 352 ? 351 : 356, high)
        case .stumble:
            moving = false
            (a, b, pitch) = (k < 172 ? 171 : 176, 174, high)
        case .stumbleLeft:
            moving = false
            (a, b, pitch) = k < 344 ? (k < 338 ? 337 : 343, 341, low) : (356, 346, high)
        case .stumbleRight:
            moving = false
            (a, b, pitch) = k < 373 ? (k < 367 ? 366 : 372, 370, low) : (385, 375, high)
        case .quickLeft:
            moving = false
            (a, b, pitch) = (222, 224, low)
        case .quickRight:
            moving = false
            (a, b, pitch) = (209, 211, low)
        case .jumpBack:
            moving = false
            if k < 243 { first = false }
            guard grounded else { return nil }
            (a, b, pitch) = (243, 245, high)
        }
        guard frame.status == 2 * frame.motion.rawValue + 1, crossed(k, a, b) else { return nil }
        if frame.motion.running { runStepCount += 1 }
        if pitch >= 32 { return Request(cue, 128, pitch, pitch + 64) }
        return quiet ? Request(cue, 24, pitch, pitch) : Request(cue, 64, pitch, pitch + 16)
    }

    // func_80071620 uses one flag across the upper-body sounds.
    private mutating func upper(_ frame: Frame, wall: Int) -> Request? {
        let threshold: Int
        switch (frame.motion, frame.status) {
        case (.stumble, 23): threshold = 173
        case (.stumbleLeft, 39): threshold = 340
        case (.stumbleRight, 43): threshold = 369
        case (.exhausted, 55) where !frame.armed: threshold = 551
        default: return nil
        }
        defer { sfxActive = frame.key >= threshold }
        guard !sfxActive && frame.key >= threshold else { return nil }
        if threshold == 551 { return Request(.breath, 64, nil, 0) }
        return Request(wall == 10 ? .stumbleMetal : .stumble, 128, nil, 64)
    }

    mutating func advance(
        _ frame: Frame, material: Int, wall: Int = 0, grounded: Bool = true,
        random: inout CombatRandom
    ) -> [Request] {
        if previous != frame.motion { runStepCount = 0 }
        previous = frame.motion
        let cue = Self.sound(on: material)
        let narrow = material == 5 || cue == .metal
        // Both pitches are drawn even when this key produces no sound.
        let low = random.rand16(.footsteps) % (narrow ? 8 : 32) - (narrow ? 4 : 16)
        let high = random.rand16(.footsteps) % (narrow ? 16 : 64) + (narrow ? 56 : 32)
        var requests = [Request]()
        if let step = contact(frame, grounded: grounded, cue: cue, low: low, high: high) { requests.append(step) }
        if let hit = upper(frame, wall: wall) { requests.append(hit) }
        return requests
    }
}
