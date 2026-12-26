import SH1Assets

/// Sound and enemy hearing use the same contact. The lower controller
/// chooses the outgoing state before advancing the incoming animation key.
struct PlayerFootsteps: Sendable {
    typealias Motion = PlayerLocomotion.Motion

    struct Frame: Sendable {
        let motion: Motion
        let status, key: Int
        var armed = false
        /// A map callback moves Harry through func_B8, which has its own rules for the closing step.
        var scripted = false

        // Stopping checks the incoming animation status even after the motor
        // has selected a new motion. Only the exhausted link counts here.
        // A callback plays the step while Harry still blends into the stance.
        var endsMovement: Bool {
            if scripted { return status == Motion.idle.linkStatus }

            return status == Motion.idle.activeStatus || status == Motion.exhausted.linkStatus
                || status == WeaponTrack.readyStatus
        }
    }

    struct Request: Equatable {
        let cue: CombatCue
        let gain: Int
        let pitch: Int?
        let noise: UInt8

        /// Whether he bumps into something, which the controller shakes for.
        var isStumble: Bool { cue == .stumble || cue == .stumbleMetal }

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

    // A prompt run-to-walk link can start after the footfall that the walk would repeat.
    mutating func skipSecondContact() { second = true }

    /// Player_FootstepSfxGet. The later maps have more places of their own, and floor 5 has another sound in MAP4_S02.
    ///
    /// - Parameters:
    ///   - location: The map, where it matters.
    ///   - point: Where the foot lands.
    static func sound(on material: Int, in location: Location? = nil, at point: SIMD2<Float> = .zero) -> CombatCue {
        switch material {
        case 2: .floor2
        case 3: .grass
        case 4: .floor4
        case 5: .hallStep
        case 6, 10, 11: .metal
        case 8: location == .town && isOnBoards(point) ? .floor2 : .floor8
        case 9: location == .townHouses ? .houseFloor9 : .floor9
        default: .concrete
        }
    }

    /// The one place of the town whose floor 8 sounds like floor 2.
    private static func isOnBoards(_ point: SIMD2<Float>) -> Bool {
        (95...105).contains(point.x) && (28...33).contains(point.y)
    }

    /// The pitches of a walking and a running step from Player_FootstepSfxGet.
    static func pitches(on material: Int, random: inout CombatRandom) -> (low: Int, high: Int) {
        let narrow = material == 5 || sound(on: material) == .metal
        let low = random.rand16(.footsteps) % (narrow ? 8 : 32) - (narrow ? 4 : 16)
        let high = random.rand16(.footsteps) % (narrow ? 16 : 64) + (narrow ? 56 : 32)
        return (low, high)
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
        let motion = frame.motion
        if frame.armed && (motion == .stepLeft || motion == .stepRight) { return nil }
        if motion.stationary, let step = settle(frame, cue: cue, low: low, high: high) { return step }
        if frame.scripted && motion.turning {
            moving = false
        } else if let moves = motion.moves {
            moving = moves
        }

        if motion == .jumpBack {
            if frame.key < 243 { first = false }
            guard grounded else { return nil }
        }

        guard let contacts = motion.contacts(at: frame.key), frame.status == motion.activeStatus,
            crossed(frame.key, contacts.first, contacts.second)
        else { return nil }

        if motion.running { runStepCount += 1 }
        let pitch = contacts.loud ? high : low
        if pitch >= 32 { return Request(cue, 128, pitch, pitch + 64) }
        return motion.quiet ? Request(cue, 24, pitch, pitch) : Request(cue, 64, pitch, pitch + 16)
    }

    /// The last step of a stop, and the heavy step at key 246.
    private mutating func settle(_ frame: Frame, cue: CombatCue, low: Int, high: Int) -> Request? {
        if moving && frame.endsMovement {
            moving = false
            return Request(cue, frame.scripted ? 64 : 24, low, low + 16)
        }

        guard frame.key == 246, !first else { return nil }

        first = true
        return Request(cue, 128, high, high + 32)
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
        _ frame: Frame, material: Int, wall: Int = 0, grounded: Bool = true, in location: Location? = nil,
        at point: SIMD2<Float> = .zero, random: inout CombatRandom
    ) -> [Request] {
        if previous != frame.motion { runStepCount = 0 }
        previous = frame.motion
        let cue = Self.sound(on: material, in: location, at: point)
        // Both pitches are drawn even when this key produces no sound.
        let (low, high) = Self.pitches(on: material, random: &random)
        var requests = [Request]()
        if let step = contact(frame, grounded: grounded, cue: cue, low: low, high: high) { requests.append(step) }
        if let hit = upper(frame, wall: wall) { requests.append(hit) }
        return requests
    }
}

extension PlayerLocomotion.Motion {
    /// The keys where each foot lands. Loud contacts take the higher pitch.
    fileprivate struct Contacts {
        let first, second: Int
        var loud = false
    }

    fileprivate var stationary: Bool {
        switch self {
        case .idle, .exhausted, .turnLeft, .turnRight: true
        default: false
        }
    }

    fileprivate var quiet: Bool {
        switch self {
        case .turnLeft, .turnRight, .stepLeft, .stepRight: true
        default: false
        }
    }

    /// Whether the next stop ends with a step. Nil leaves the last answer in place.
    fileprivate var moves: Bool? {
        switch self {
        case .idle, .exhausted, .turnLeft, .turnRight, .look: nil
        case .walk, .run, .back, .stepLeft, .stepRight, .runLeft, .runRight: true
        default: false
        }
    }

    /// Some one-shot motions land the same foot twice, so the key picks the pair.
    fileprivate func contacts(at key: Int) -> Contacts? {
        switch self {
        case .idle, .exhausted, .look: nil
        case .turnLeft: Contacts(first: 187, second: 191)
        case .turnRight: Contacts(first: 204, second: 200)
        case .back: Contacts(first: 52, second: 63)
        case .walk: Contacts(first: 18, second: 6)
        case .run: Contacts(first: 31, second: 41, loud: true)
        case .stepLeft: Contacts(first: 93, second: 83)
        case .stepRight: Contacts(first: 118, second: 108)
        case .runRight: Contacts(first: 145, second: 139, loud: true)
        case .runLeft: Contacts(first: 131, second: 125, loud: true)
        case .wallRight: Contacts(first: key < 152 ? 151 : 156, second: 154, loud: true)
        case .wallLeft: Contacts(first: 164, second: key < 162 ? 161 : 166, loud: true)
        case .stopLeft: Contacts(first: key < 323 ? 322 : 327, second: 324, loud: true)
        case .stopRight: Contacts(first: 353, second: key < 352 ? 351 : 356, loud: true)
        case .stumble: Contacts(first: key < 172 ? 171 : 176, second: 174, loud: true)
        case .stumbleLeft:
            key < 344
                ? Contacts(first: key < 338 ? 337 : 343, second: 341) : Contacts(first: 356, second: 346, loud: true)
        case .stumbleRight:
            key < 373
                ? Contacts(first: key < 367 ? 366 : 372, second: 370) : Contacts(first: 385, second: 375, loud: true)
        case .quickLeft: Contacts(first: 222, second: 224)
        case .quickRight: Contacts(first: 209, second: 211)
        case .jumpBack: Contacts(first: 243, second: 245, loud: true)
        }
    }
}
