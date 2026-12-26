import Foundation

/// The end of the fight on the merry-go-round, MapEvent_CutsceneCybilDeath of MAP6_S04. A movie leads to it.
package struct CarouselFinale: Sendable {
    /// Set once Cybil has no health left. The row of the movie waits for it.
    private static let movieFlag = 446
    /// The message without a text that keeps the last picture on the screen.
    private static let message = 41

    /// Harry holds Cybil, his state 162.
    package static let heroFrames = 1237...1336

    package let track: SceneTrack
    package let heroKeys: HeroKeys
    /// How long the last picture stays after the scene has begun, in seconds.
    package let duration: Double

    init(_ library: Library, overlay: Data) throws {
        track = try SceneTrack(library.file("ANIM/PARK.DMS"))
        heroKeys = try HeroKeys(bank: library.file("ANIM/HBM6_S4B.ANM"), story: [Self.heroFrames])
        guard let last = try StoryMessage.timed(Self.message...Self.message, in: MapMessages(overlay)).first else {
            throw FormatError("Missing the end of the fight in MAP6_S04.")
        }

        duration = last.duration
    }

    /// The movie before the scene.
    static func media(_ library: Library, overlay: Data) throws -> StoryMedia {
        for event in try MapEvent.decode(overlay) where event.requiredFlag == movieFlag {
            guard case .movie(let parameter) = event.target else { continue }

            return try library.storyMedia(movie: MapStory.movie(parameter, in: library), commands: [])
        }
        throw FormatError("Missing the movie of the fight in MAP6_S04.")
    }
}
