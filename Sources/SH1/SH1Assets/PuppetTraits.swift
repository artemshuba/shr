import Foundation

/// One of the four rows that Init chooses from: the Doctor and three kinds of Nurse. All values are Q12.
package struct PuppetTraits: Sendable {
    private enum Offset {
        static let health = 0x0, stagger = 0x4, sight = 0x8, pace = 0xc
        static let scale = 0x18, voice = 0x1c, slash = 0x20, tracks = 0x24, push = 0x2c
    }

    static let size = 52

    package let health: Int
    /// Damage in total that makes it stagger.
    package let stagger: Int
    /// Multiplies how far it sees and from where it runs at Harry.
    package let sight: Int
    /// Multiplies how fast it walks.
    package let pace: Int
    /// The size of the body, which also multiplies how fast it runs.
    package let scale: Int
    /// How far a hit pushes it.
    package let push: Int
    /// The attack ID of its slash.
    package let slash: Int
    /// The first or the second row of sounds.
    let voice: Int
    /// The overlay's address of the animation pairs.
    let tracks: Int

    init(_ map: Data, at row: Int) {
        func word(_ field: Int) -> Int { Int(Int32(truncatingIfNeeded: map.u32(row + field))) }
        health = word(Offset.health)
        stagger = word(Offset.stagger)
        sight = word(Offset.sight)
        pace = word(Offset.pace)
        scale = word(Offset.scale)
        push = word(Offset.push)
        slash = word(Offset.slash)
        voice = word(Offset.voice)
        tracks = map.u32(row + Offset.tracks)
    }
}
