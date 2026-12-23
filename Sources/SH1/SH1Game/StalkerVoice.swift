import SH1Assets

/// sharedFunc_800D7E04 and sharedFunc_800D7BE8, the Stalker's cries. Control
/// and damage ask for one, and it is heard a moment later. A more urgent cry
/// takes the place of one that has not finished. Every time is in Q12 seconds.
struct StalkerVoice: Sendable {
    typealias Cry = StalkerControl.Cry
    typealias Emit = (CombatSound.Sample, _ volume: Int, _ pitch: Int?) -> Void

    /// When a cry is heard and how long it keeps equal ones away.
    private struct Timing {
        let priority: Int
        /// The random head start is shorter than this.
        let headStart: Int
        /// The cry starts after this time.
        let start: Int
        /// The voice is free again after this time, which includes `skip`.
        let end: Int

        init(_ cry: Cry) {
            (priority, headStart, start, end) =
                switch cry {
                case .hurt: (3, 819, 819, 7372)  // 0.2, 0.2 and 1.8 s
                case .notice: (2, 1228, 2048, 2048)  // 0.3, 0.5 and 0.5 s
                case .attack: (2, 1228, 2457, 11468)  // 0.3, 0.6 and 2.8 s
                case .grab: (2, 1228, 819, 12288)  // 0.3, 0.2 and 3 s
                }
        }
    }

    /// A cry that started moves its own time on by 1 s, past the moment to start.
    private static let skip = 4096
    private static let volume = 128

    let species: StalkerMap.Species

    /// sfxId_102, the cry asked for last. It stays after the cry is over.
    private(set) var cry: Cry?
    /// field_10A. Zero once the voice is free.
    private(set) var priority = 0
    /// timer_108
    private(set) var time = 0
    /// The cry that the last request replaced.
    private var replaced: Cry?

    init(_ species: StalkerMap.Species) {
        self.species = species
    }

    /// The original also stops a sound on the very first request, although there
    /// is no cry before it. It then reads outside its sound table.
    mutating func request(_ next: Cry, random: inout CombatRandom) {
        let timing = Timing(next)
        guard priority < timing.priority else { return }

        priority = timing.priority
        time = random.rand16(.voice) % timing.headStart
        replaced = cry
        cry = next
    }

    /// `unaware` is true while the Stalker neither knows of Harry nor lies on
    /// the ground. The original then makes a draw that nothing uses.
    mutating func update(delta: Int, unaware: Bool, random: inout CombatRandom, emit: Emit) {
        if let replaced {
            emit(.stop(replaced.cue(of: species)), 0, nil)
            self.replaced = nil
        }
        guard priority > 0, let cry else {
            if unaware { _ = random.rand16(.voice) }
            return
        }

        // Only the cry of pain checks its time before it moves on.
        if cry != .hurt { time += delta }
        advance(cry, random: &random, emit: emit)
        if cry == .hurt { time += delta }
    }

    private mutating func advance(_ cry: Cry, random: inout CombatRandom, emit: Emit) {
        let timing = Timing(cry)
        if cry == .notice {
            guard time > timing.start else { return }

            // One Stalker in eight stays silent.
            if random.rand16(.voice) & 7 != 0 { emit(.cue(cry.cue(of: species)), Self.volume, nil) }
            priority = 0
        } else if time > timing.start && time < timing.start + Self.skip {
            emit(.cue(cry.cue(of: species)), Self.volume, nil)
            time += Self.skip
        } else if time > timing.end {
            priority = 0
        }
    }
}

extension StalkerControl.Cry {
    func cue(of species: StalkerMap.Species) -> CombatCue {
        switch (self, species) {
        case (.notice, .stalker): .stalkerNotice
        case (.attack, .stalker): .stalkerAttack
        case (.hurt, .stalker): .stalkerHurt
        case (.grab, .stalker): .stalkerGrab
        case (.notice, .mumbler): .mumblerNotice
        case (.attack, .mumbler): .mumblerAttack
        case (.hurt, .mumbler): .mumblerHurt
        case (.grab, .mumbler): .mumblerGrab
        }
    }
}
