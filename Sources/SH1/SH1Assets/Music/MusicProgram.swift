/// An instrument of a music bank, a `ProgAtr` of libsnd with its tones.
package struct MusicProgram: Sendable {
    package let volume, pan: Int
    package let tones: [MusicTone]
}
