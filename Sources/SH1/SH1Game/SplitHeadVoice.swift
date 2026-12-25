import SH1Assets

/// The steps and the idle voice, SplitHead sharedFunc_800CF990.
struct SplitHeadVoice: Sendable {
    /// One foot and the keys that it stands on.
    private struct Foot {
        let keys: [ClosedRange<Int>]
        /// From the way that the body faces.
        let yaw: Int
    }

    /// A sound and where it comes from, as a direction from the body and a distance. Q12
    struct Step: Equatable, Sendable {
        let yaw, volume, pitch: Int
        static let distance = 4915
    }

    /// The front feet. The table of the original has the hind ones too, without a sound.
    private static let feet = [
        Foot(keys: [147...161, 187...200], yaw: 512),
        Foot(keys: [132...146, 160...161, 172...186, 199...201], yaw: -512),
    ]
    /// 24 keys a second in Q12, for which a step is the loudest.
    private static let fullRate = 98304

    private var stands = [Bool](repeating: false, count: feet.count)
    /// field_10C, the time before the next voice. Q12 seconds
    private var rest = 0

    mutating func step(key: Int, strideRate: Int, yaw: Int, random: inout CombatRandom) -> [Step] {
        let pace = (strideRate << 12) / Self.fullRate
        let volume = (pace >> 7) + 96, pitch = (pace >> 6) - 64 + (random.rand16(.pitch) & 7)
        return Self.feet.indices.compactMap { index in
            let foot = Self.feet[index], down = foot.keys.contains { $0.contains(key) }
            defer { stands[index] = down }
            return down && !stands[index] ? Step(yaw: yaw + foot.yaw, volume: volume, pitch: pitch) : nil
        }
    }

    /// Answers what the control has asked for, unless the last voice still sounds.
    mutating func speak(call: Bool, grunt: Bool, delta: Int, random: inout CombatRandom) -> CombatCue? {
        guard rest == 0 else {
            rest = max(0, rest - delta)
            return nil
        }

        if call {
            rest = 12288 + random.rand16(.voice) % 8192
            return .splitCall
        }
        guard grunt else { return nil }

        rest = 6144 + random.rand16(.voice) % 4096
        return .splitGrunt
    }
}
