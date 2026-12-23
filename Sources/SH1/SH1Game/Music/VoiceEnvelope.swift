/// The volume envelope of one SPU voice, stepped at 44.1 kHz.
///
/// Source: psx-spx, "SPU Volume and ADSR Generator" and "Envelope Operation".
struct VoiceEnvelope: Sendable {
    enum Phase: Sendable {
        case attack
        case decay
        case sustain
        case release
    }

    /// The speed and shape of one phase.
    private struct Rate {
        /// A rate of all ones never moves.
        private static let slowest = 0x7f
        private static let exponentialKnee = 0x6000

        /// Seven bits, a shift above a two-bit step.
        let code: Int
        let isExponential: Bool
        let isFalling: Bool

        /// Advances the level by one sample. The counter carries fractions of a step.
        @inline(__always)
        func advance(_ level: inout Int, counter: inout Int) {
            let shift = code >> 2
            var step = 7 - (code & 3)
            if isFalling { step = ~step }
            step <<= max(0, 11 - shift)
            var increment = 0x8000 >> max(0, shift - 11)

            if isExponential && isFalling {
                step = (step * level) >> 15
            } else if isExponential && level > Self.exponentialKnee {
                switch shift {
                case ..<10: step /= 4
                case 10:
                    step /= 2
                    increment /= 2
                default: increment /= 4
                }
            }
            if code != Self.slowest { increment = max(1, increment) }

            counter += increment
            guard counter & 0x8000 != 0 else { return }

            counter = 0
            level = min(VoiceEnvelope.fullLevel, max(0, level + step))
        }
    }

    private static let fullLevel = 0x7fff
    /// Sustain levels are multiples of this, starting at one.
    private static let sustainUnit = 0x800

    private(set) var level = 0
    private(set) var phase = Phase.attack
    private var counter = 0
    private var rate: Rate
    private var attackDecay, sustainRelease: Int

    init(attackDecay: Int, sustainRelease: Int) {
        self.attackDecay = attackDecay
        self.sustainRelease = sustainRelease
        rate = Self.rate(of: .attack, attackDecay, sustainRelease)
    }

    mutating func setRates(attackDecay: Int, sustainRelease: Int) {
        self.attackDecay = attackDecay
        self.sustainRelease = sustainRelease
        rate = Self.rate(of: phase, attackDecay, sustainRelease)
    }

    mutating func release() {
        if phase != .release { enter(.release) }
    }

    mutating func advance() {
        rate.advance(&level, counter: &counter)
        if phase == .attack && level == Self.fullLevel { enter(.decay) }
        if phase == .decay && level <= ((attackDecay & 15) + 1) * Self.sustainUnit { enter(.sustain) }
    }

    private mutating func enter(_ next: Phase) {
        phase = next
        counter = 0
        rate = Self.rate(of: next, attackDecay, sustainRelease)
    }

    private static func rate(of phase: Phase, _ attackDecay: Int, _ sustainRelease: Int) -> Rate {
        switch phase {
        case .attack:
            Rate(code: attackDecay >> 8 & 0x7f, isExponential: attackDecay & 0x8000 != 0, isFalling: false)
        case .decay:
            Rate(code: (attackDecay >> 4 & 0x0f) << 2, isExponential: true, isFalling: true)
        case .sustain:
            Rate(
                code: sustainRelease >> 6 & 0x7f, isExponential: sustainRelease & 0x8000 != 0,
                isFalling: sustainRelease & 0x4000 != 0)
        case .release:
            Rate(code: releaseCode(sustainRelease & 0x1f), isExponential: sustainRelease & 0x20 != 0, isFalling: true)
        }
    }

    /// Release has no step bits. Only its slowest shift stops completely.
    private static func releaseCode(_ shift: Int) -> Int {
        shift == 0x1f ? 0x7f : shift << 2
    }
}
