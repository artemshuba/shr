/// One tone of an instrument, a `VagAtr` of libsnd.
package struct SoundTone: Sendable {
    package let notes: ClosedRange<Int>
    /// Note and 1/128 semitones at which the sample plays at 44.1 kHz.
    package let center, shift: Int
    package let volume, pan: Int
    /// Whether the tone asks for the reverb of the sound chip.
    package let hasReverb: Bool
    /// Semitones for a full pitch bend down and up.
    package let bendDown, bendUp: Int
    /// The packed envelope registers ADSR1 and ADSR2.
    package let attackDecay, sustainRelease: Int
    /// Index into ``SoundBank/samples``.
    package let sample: Int
}
