import Foundation

/// The end of the fight on the merry-go-round, MapEvent_CutsceneCybilDeath of MAP6_S04. A movie leads to it.
/// A class, for the same reason as ``CafeTrack``.
package final class CarouselFinale: Sendable {
    /// Set once Cybil has no health left. The row of the movie waits for it.
    private static let movieFlag = 446
    /// The message without a text that keeps the last picture on the screen.
    private static let message = 41

    /// Harry holds Cybil, his state 162.
    package static let heroFrames = 1237...1336

    private static let storyFrames = (CarouselRescue.HeroFrames.all + [heroFrames])
        .sorted { $0.lowerBound < $1.lowerBound }

    package let track: SceneTrack
    /// Harry's clips in this scene and in the one of ``rescue``.
    package let heroKeys: HeroKeys
    /// How long the last picture stays after the scene has begun, in seconds.
    package let duration: Double
    /// The other end of the fight, if Harry has the Aglaophotis.
    package let rescue: CarouselRescue

    init(_ library: Library, overlay: Data, texts: MapMessages) throws {
        track = try SceneTrack(library.file("ANIM/PARK.DMS"))
        heroKeys = try HeroKeys(bank: library.file("ANIM/HBM6_S4B.ANM"), story: Self.storyFrames)
        rescue = try CarouselRescue(library, overlay: overlay, texts: texts)
        guard let last = try StoryMessage.timed(Self.message...Self.message, in: texts).first else {
            throw FormatError("Missing the end of the fight in MAP6_S04.")
        }

        duration = last.duration
    }

    /// The movie before the scene, and the voices of ``rescue``.
    static func media(_ library: Library, overlay: Data) throws -> StoryMedia {
        for event in try MapEvent.decode(overlay) where event.requiredFlag == movieFlag {
            guard case .movie(let parameter) = event.target else { continue }

            return try library.storyMedia(
                movie: MapStory.movie(parameter, in: library), commands: CarouselRescue.voiceCommands(overlay))
        }
        throw FormatError("Missing the movie of the fight in MAP6_S04.")
    }
}
