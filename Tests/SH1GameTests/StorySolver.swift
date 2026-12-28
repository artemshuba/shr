import SHCore
@testable import SH1Assets
@testable import SH1Game

/// Solves a riddle with the buttons of the player.
struct StorySolver {
    /// How near the cursor has to come, in pixels.
    private static let reach = 2
    /// The pictures between two buttons, and those that the riddle needs after an answer.
    private static let pressInterval = 4, pause = 15

    let riddle: StoryRiddle
    private var presses = 0, rest = 0
    /// The picture has no cursor while something moves. A button would count then all the same.
    private var hadCursor = false

    init(_ riddle: StoryRiddle) { self.riddle = riddle }

    /// - Returns: The buttons to hold, or nil if the riddle does not wait for anything.
    mutating func controls(in world: inout World, picture: Int) -> Set<Control>? {
        if rest > 0 {
            rest -= 1
            return []
        }

        let isDue = picture.isMultiple(of: Self.pressInterval)
        if let cursor = world.cursor {
            hadCursor = true
            return move(from: cursor, in: &world, isDue: isDue)
        }
        if let lock = StoryLock(world.picture), !riddle.discs.isEmpty {
            return isDue ? lock.turn(to: riddle.discs) : []
        }
        if hadCursor && world.page == nil && riddle.target(after: presses) != nil { return [] }
        if let question = world.question, !riddle.answers.isEmpty { return answer(question, in: &world, isDue: isDue) }
        // A press in the picture that sets a question up would answer it unseen.
        return riddle.answers.isEmpty || world.page != nil ? nil : []
    }

    private mutating func move(from cursor: SIMD2<Int>, in world: inout World, isDue: Bool) -> Set<Control> {
        guard let target = riddle.target(after: presses) else {
            if isDue { world.decline() }
            return []
        }

        let gap = target &- cursor
        var way = Set<Control>()
        if abs(gap.x) > Self.reach { way.insert(gap.x > 0 ? .right : .left) }
        if abs(gap.y) > Self.reach { way.insert(gap.y > 0 ? .backward : .forward) }
        if way.isEmpty { press(in: &world) }
        return way
    }

    private mutating func answer(_ question: PromptReader, in world: inout World, isDue: Bool) -> Set<Control> {
        guard isDue, let rollout = question.rollout else { return [] }
        guard rollout.isComplete else {
            world.interact()
            return []
        }

        let isLast = !riddle.answers.indices.contains(presses)
        let wanted = isLast ? question.prompt.count - 1 : riddle.answers[presses]
        let selection = question.selection.rawValue
        guard selection == wanted else { return [selection < wanted ? .backward : .forward] }

        press(in: &world)
        return []
    }

    private mutating func press(in world: inout World) {
        world.interact()
        presses += 1
        rest = Self.pause
    }
}
