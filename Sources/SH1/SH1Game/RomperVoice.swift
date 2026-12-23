import SH1Assets

/// sharedFunc_800E60FC_2_s02, JACK's sounds after his animation. Every timer
/// is in Q12 seconds. Requests from the control expire on this update.
struct RomperVoice: Sendable {
    typealias Emit = (CombatSound.Sample, _ volume: Int, _ pitch: Int?) -> Void

    /// The keys that make a step, two in a row, with its loudness and tone.
    private struct Step {
        let key: Int
        let volume: Int
        let pitch: Int
        var other = false  // uses the second latch
    }

    private static let painPause = 3276  // 0.8 s
    private static let holdPause = 13107  // 3.2 s, about the length of the growl
    private static let breathPause = 18432...26623  // 4.5 to 6.5 s
    /// Half of the 450 HP that the source treats as full health.
    private static let weak = 225 * 4096
    private static let volume = 128

    private(set) var pain = 0
    private(set) var hold = 0
    private(set) var breath = 0
    private var stepped = false
    private var otherStepped = false

    /// `struck` is true when a hit took health on this update, `drained` when
    /// JACK bled Harry.
    mutating func update(
        delta: Int, clock: RomperPlayback, health: Int, struck: Bool, drained: Bool,
        random: inout CombatRandom, emit: Emit
    ) {
        walk(clock, random: &random, emit: emit)

        if pain > 0 {
            pain = max(0, pain - delta)
        } else if struck {
            pain = Self.painPause
            emit(.cue(.jackPain), Self.volume, nil)
        }

        let holding = clock.motion == .pin && clock.active
        growl(holding: holding, delta: delta, emit: emit)
        if drained { emit(.cue(.jackDrain), 120 + random.rand16(.voice) % 16, nil) }

        guard !holding && pain == 0 && health > 0 else { return }

        if breath > 0 {
            breath = max(0, breath - delta)
        } else {
            emit(.cue(.jackBreath), (Self.loudness(health) + random.rand16(.voice) % 16) >> 1, nil)
            breath = Self.breathPause.lowerBound + random.rand16(.voice) % Self.breathPause.count
        }
    }

    /// Romper_FootstepSfxPlay. Both keys of a step share one latch. A clip
    /// without steps clears both latches, one with a single step only its own.
    private mutating func walk(_ clock: RomperPlayback, random: inout CombatRandom, emit: Emit) {
        let steps = clock.active ? Self.steps(clock.motion) : []
        if steps.isEmpty {
            stepped = false
            otherStepped = false
        }

        for step in steps {
            let down = (step.key...step.key + 1).contains(clock.frame)
            if down && !(step.other ? otherStepped : stepped) {
                emit(.cue(.jackStep), step.volume, step.pitch + random.rand16(.pitch) % 16 - 7)
            }
            if step.other { otherStepped = down } else { stepped = down }
        }
    }

    /// Repeats over Harry until the hold ends, which cuts the sound off.
    private mutating func growl(holding: Bool, delta: Int, emit: Emit) {
        if holding && hold == 0 {
            hold = Self.holdPause
            emit(.cue(.jackHold), Self.volume, nil)
        } else if holding {
            hold = max(0, hold - delta)
        } else if hold > 0 {
            hold = 0
            emit(.stop(.jackHold), 0, nil)
        }
    }

    private static func steps(_ motion: RomperMotion) -> [Step] {
        switch motion {
        case .leap: [Step(key: 4, volume: 196, pitch: 32)]
        case .land: [Step(key: 13, volume: 128, pitch: -32)]
        case .miss: [Step(key: 17, volume: 128, pitch: -32)]
        case .tumble: [Step(key: 95, volume: 128, pitch: -32, other: true), Step(key: 96, volume: 128, pitch: -32)]
        case .run: [Step(key: 116, volume: 128, pitch: 0, other: true), Step(key: 129, volume: 128, pitch: 0)]
        case .creep: [Step(key: 139, volume: 32, pitch: -64, other: true), Step(key: 146, volume: 32, pitch: -64)]
        default: []
        }
    }

    /// Falls with the health below 225 HP. The original division overflows
    /// 32 bits above 128 HP, so JACK is quietest there and not near death.
    private static func loudness(_ health: Int) -> Int {
        guard health <= weak else { return 120 }

        let scaled = Int(Int32(truncatingIfNeeded: health << 12))
        return ((scaled / (2 * weak)) >> 6) + 56
    }
}
