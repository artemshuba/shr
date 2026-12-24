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
    #expect(ChipAudio(map: map, output: SoundOutput(isMuted: true) { _ in }) != nil)
}
