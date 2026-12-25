import Foundation

/// A movie of MAP7_S03 that follows the scene after one of the last fights.
package enum LastMovie: Int, CaseIterable, Sendable {
    /// After Harry has called for Cheryl.
    case farewell
    /// After the Incubus has died and Harry has the baby.
    case ruin
    /// After Harry has run away with the baby.
    case escape
    /// Before the staff roll, after both fights.
    case ending

    /// The event flag that its row waits for.
    var requiredFlag: Int {
        switch self {
        case .farewell: 586
        case .ruin: 579
        case .escape: 585
        case .ending: 590
        }
    }

    /// The event flag that it leaves behind.
    package var shownFlag: Int {
        switch self {
        case .farewell, .escape: 590
        case .ruin: 580
        case .ending: 589
        }
    }

    /// - Parameter voices: The commands of the voices that belong to the scenes before it.
    func load(_ library: Library, overlay: Data, voices: [Int] = []) throws -> StoryMedia {
        for event in try MapEvent.decode(overlay) where event.requiredFlag == requiredFlag {
            guard case .movie(let parameter) = event.target else { continue }

            return try library.storyMedia(movie: MapStory.movie(parameter, in: library), commands: voices)
        }
        throw FormatError("Missing a movie of the fight in MAP7_S03.")
    }
}
