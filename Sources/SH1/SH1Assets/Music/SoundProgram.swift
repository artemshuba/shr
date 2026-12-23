/// An instrument of a sound bank, a `ProgAtr` of libsnd with its tones.
package struct SoundProgram: Sendable {
    package let volume, pan: Int
    package let tones: [SoundTone]
}
