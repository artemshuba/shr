import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The whole story from the town to the names of the people who have made the game, in legs that run side by side.
@Suite(.needsDisc)
struct StoryRouteTests {
    /// `e_GameEnding`: Harry has saved Cybil, and Kaufmann has got his bottle back.
    private static let bestEnding = 1

    @Test(arguments: StoryRoute.names) func everyStepWorks(_ name: String) throws {
        let route = try StoryRoute(name)
        var walker = try #require(try StoryWalker(route))
        for step in route.steps {
            let works = try walker.take(step)
            try #require(works, "\(step)")
        }

        // Harry comes to the next leg with all that it begins with.
        guard let next = StoryRoute.names.firstIndex(of: name).map({ $0 + 1 }), next < StoryRoute.names.count else {
            #expect(walker.hasSeenNames && walker.world.resultsScreen?.result.ending == .goodPlus)
            // The card knows this ending from now on.
            #expect(walker.world.saveCard.hasSeen(ending: Self.bestEnding))
            walker.leaveResults()
            #expect(walker.world.nextLocation == .opening && walker.world.departure == nil)
            return
        }

        let goal = try StoryRoute(StoryRoute.names[next])
        #expect(walker.world.map.location == goal.start)
        #expect(goal.flags.subtracting(walker.arrivalFlags) == [])
        let missing = goal.items.filter { walker.world.belongings.counts[StoryItem(rawValue: $0), default: 0] == 0 }
        #expect(missing == [])
    }
}
