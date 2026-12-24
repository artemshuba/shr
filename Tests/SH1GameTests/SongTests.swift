import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

// The original player at decompilation revision ae9ba34, built for the host as in `MusicTests`, plays the first four
// seconds of each song with every layer at full volume. All 40 songs were compared once for 90 seconds, without a
// difference. These six are the ones with something that the crash site lacks: 5 and 10 name programs that their
// banks do not have, and the others turn the right side of their channels over or refresh the pitch.
@Test(
    .needsDisc,
    arguments: [
        (5, 0xd1fa_6de1_66b3_a7e1),
        (6, 0xe876_4ae4_80a9_a340),
        (10, 0x017e_8eca_b00d_65a1),
        (12, 0xeb33_9b43_4b8c_42d0),
        (20, 0xc636_eb11_37a6_3a75),
        (40, 0xe77b_a295_cda1_55ea),
    ] as [(Int, UInt64)])
func songMatchesTheOriginalPlayer(number: Int, digest: UInt64) throws {
    let library = try TestDisc.library()
    let song = try MapMusic(song: number, ambience: 2, catalog: library.soundCatalog(), library: library)
    var chip = SoundChip(song)
    let samples = (0..<4 * 44100).lazy.flatMap { index in
        if index.isMultiple(of: 1764) {
            chip.apply(MusicMix(layers: [Int](repeating: 127, count: 8), sequence: 39))
        }
        let sample = chip.next()
        return [sample.left, sample.right]
    }

    #expect(ReferenceDigest.of(samples) == digest)
}

/// The streets keep the first layer of song 6 by day, behind Harry's first steps.
@Test(.needsDisc)
func townPlaysItsSong() throws {
    let map = try TestDisc.map(.town)
    #expect(map.songs.map(\.number) == [6])
    #expect(try map.songs[0].reverbDepth == TestDisc.library().soundCatalog().ambience(0x0b).reverbDepth)

    var world = World(map: map)
    for _ in 0..<12 * 30 { world.advance(seconds: 1 / 30, controls: [], running: false) }
    #expect(world.musicMix == MusicMix(layers: [0, 127, 0, 0, 0, 0, 0, 0], sequence: 39))
}
