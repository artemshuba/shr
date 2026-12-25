import SH1TestSupport
import Testing
@testable import SHR

// Combat Test loads the street without the story and its song. The chip still has to play the fight
// and the ambience there.
@MainActor
@Test(.needsDisc)
func practiceHasAChip() throws {
    let map = try TestDisc.map(.opening, loadStory: false)
    #expect(map.songs.isEmpty)
    #expect(ChipAudio(map: map, mix: nil, after: nil, output: SoundOutput(isMuted: true) { _ in }) != nil)
}

// The arena plays its fire on the chip, which needs the map's bank.
@MainActor
@Test(.needsDisc)
func arenaHasAChip() throws {
    let map = try TestDisc.map(.boilerRoom, loadStory: false)
    #expect(ChipAudio(map: map, mix: nil, after: nil, output: SoundOutput(isMuted: true) { _ in }) != nil)
}
