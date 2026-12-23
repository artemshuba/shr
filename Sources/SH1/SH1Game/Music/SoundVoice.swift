import SH1Assets

/// One voice of the PlayStation sound chip at 44.1 kHz: an ADPCM sample, its pitch,
/// an envelope and two volumes.
struct SoundVoice: Sendable {
    /// `SpuGetKeyStatus`.
    enum Status: Sendable {
        case off
        case on
        case releasing
        /// The sample has ended, but nobody released the key.
        case ended
    }

    /// The highest register value plays four source samples for each output sample.
    private static let highestPitch = 0x4000
    /// Pitch units in one source sample.
    private static let sampleLength = 0x1000
    /// The interpolation reads three samples before the current one.
    private static let lookBehind = 3
    /// Registers of `rr_off`, which silence a voice within a few samples.
    static let cutRates = (attackDecay: 0x8000, sustainRelease: 0)

    /// Q14, where 0x4000 is full volume.
    var left = 0
    var right = 0
    var pitch = 0
    /// Whether the voice also feeds the reverb.
    var hasReverb = false
    private var envelope = VoiceEnvelope(attackDecay: 0, sustainRelease: 0)
    private var sample: VoiceSample?
    private var isHeld = false
    private var block = 0
    private var position = 0
    private var history = VoiceSample.History()
    private var decoded = [Int32](repeating: 0, count: lookBehind + VoiceSample.samplesPerBlock)

    var status: Status {
        let isSounding = envelope.level != 0
        return switch (isHeld, isSounding) {
        case (true, true): .on
        case (true, false): .ended
        case (false, true): .releasing
        case (false, false): .off
        }
    }

    mutating func keyOn(_ sample: VoiceSample, attackDecay: Int, sustainRelease: Int) {
        self.sample = sample
        isHeld = true
        envelope = VoiceEnvelope(attackDecay: attackDecay, sustainRelease: sustainRelease)
        block = 0
        position = 0
        history = .init()
        for index in decoded.indices { decoded[index] = 0 }
        sample.decode(block: 0, history: &history, into: &decoded, at: Self.lookBehind)
    }

    mutating func keyOff() {
        isHeld = false
        envelope.release()
    }

    mutating func setRates(attackDecay: Int, sustainRelease: Int) {
        envelope.setRates(attackDecay: attackDecay, sustainRelease: sustainRelease)
    }

    /// The next output sample at the volume of each side.
    mutating func next() -> (left: Int, right: Int) {
        guard let sample else { return (0, 0) }

        let index = position / Self.sampleLength
        let tone = VoiceInterpolation.value(decoded, at: index, phase: position >> 4 & 0xff)
        let value = (tone * envelope.level) >> 15
        let output = (left: (value * left) >> 14, right: (value * right) >> 14)

        envelope.advance()
        position += min(pitch, Self.highestPitch)
        while position >= VoiceSample.samplesPerBlock * Self.sampleLength {
            position -= VoiceSample.samplesPerBlock * Self.sampleLength
            guard advanceBlock(of: sample) else {
                stop()
                return output
            }
        }

        if envelope.phase == .release && envelope.level == 0 { self.sample = nil }
        return output
    }

    /// Returns false at the end of a sample that does not repeat.
    private mutating func advanceBlock(of sample: VoiceSample) -> Bool {
        block += 1
        if block == sample.blockCount {
            guard let loop = sample.loopBlock else { return false }
            block = loop
        }

        for index in 0..<Self.lookBehind { decoded[index] = decoded[VoiceSample.samplesPerBlock + index] }
        sample.decode(block: block, history: &history, into: &decoded, at: Self.lookBehind)
        return true
    }

    /// The chip drops the envelope to zero without a release.
    private mutating func stop() {
        sample = nil
        envelope = VoiceEnvelope(attackDecay: 0, sustainRelease: 0)
    }
}
