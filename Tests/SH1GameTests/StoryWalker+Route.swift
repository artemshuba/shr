import SHCore
import SH1TestSupport
import simd
@testable import SH1Assets
@testable import SH1Game

/// Walks a route through the story. The enemies on the way are not there, the locks and the bosses give in at once, and
/// Cybil gets what heals her.
extension StoryWalker {
    /// Pictures that a scene may take, with its fight. The longest one goes on to the end of the game, with its movie.
    private static let mostPictures = 45_000
    /// Pictures without a scene after which nothing more comes. Some scenes wait until Harry has landed.
    private static let quietPictures = 30
    /// Pictures that the map needs to see where Harry is.
    private static let look = 6
    /// Ticks in which a row has to begin, and those after which Harry stands in his place again.
    private static let mostTicks = 120, ticksInPlace = 20
    private static let tickRate = 60.0

    /// The stairs of the lighthouse: their middle, the way of Harry around it, and the angle that he looks ahead.
    private static let stairs = SIMD2<Float>(-20, 20), stairRadius: Float = 0.98, stairLead: Float = 0.4
    /// Behind this corner the map takes Harry for somebody at the foot of the stairs.
    private static let stairCorner: Float = 1.75
    private static let stairPictures = 2500
    /// Harry goes on while he looks this near to his way, and turns while he is further from it.
    private static let straight: Float = 0.5, exact: Float = 0.15
    /// Whoever has been at the top of the lighthouse, and whoever stands at its foot.
    private static let hasSeenLight = 410, isAtFoot = 416

    /// Harry at the start of a route, after the scenes that wait for him there.
    init?(_ route: StoryRoute) throws {
        try self.init(route.start, at: route.place, flags: route.flags, items: route.items)
        guard try goOn() else { return nil }
    }

    /// - Returns: Whether it worked. Harry is free then, or in the next map.
    mutating func take(_ step: StoryRoute.Step) throws -> Bool {
        guard world.map.location == step.map else { return false }

        switch step.action {
        case .row(let row, let button):
            guard let event = world.map.story?.events.first(where: { $0.row == row }) else { return false }

            let lift = button.flatMap { StoryRiddle.lift(of: step.map, row: event)?[$0] }
            solver = (lift ?? StoryRiddle.riddle(of: step.map, row: event)).map(StorySolver.init)
            guard begin(event, at: step.place, yaw: step.yaw) else { return false }
        case .walk:
            stand(at: step.place, yaw: step.yaw)
            for _ in 0..<Self.look { tick() }
        case .climb:
            climb()
        }

        defer { solver = nil }

        return try goOn()
    }

    /// Goes on until Harry is free, through every map that the scenes take him to.
    private mutating func goOn() throws -> Bool {
        while try settle() {
            guard let next = world.nextLocation, next != .opening else { return true }
            guard let departure = world.departure else { return false }

            solver = nil
            arrivalFlags = departure.flags
            world = World(
                map: try TestDisc.map(next), combatAssets: try TestDisc.combatAssets(), isPractice: false,
                arrival: departure)
        }
        return false
    }

    private mutating func stand(at place: SIMD2<Float>, yaw: Float) {
        world.player.place(at: place, facing: yaw, collision: world.collision)
    }

    private mutating func begin(_ event: MapEvent, at place: SIMD2<Float>, yaw: Float) -> Bool {
        if event.activation == .item {
            stand(at: place, yaw: yaw)
            let wanted = world.events.wantedItems(at: place, yaw: yaw, worldLit: true)
            guard let item = event.requiredItem, let row = wanted[StoryItem(rawValue: item)], row.row == event.row
            else { return false }

            world.events.select(row)
            world.prepareSelection()
            world.advance(seconds: 1 / Self.tickRate, controls: [], running: false)
            return true
        }

        for tick in 0..<Self.mostTicks {
            if tick.isMultiple(of: Self.ticksInPlace) { stand(at: place, yaw: yaw) }
            if event.activation == .button { world.interact() }
            world.advance(seconds: 1 / Self.tickRate, controls: [], running: false)
            let isDone = event.completeFlag != 0 && flags.contains(event.completeFlag)
            if world.events.current != nil || world.script != nil || isDone { return true }
        }
        return false
    }

    /// Goes on until no scene is left and no boss lives.
    private mutating func settle() throws -> Bool {
        var quiet = 0, height = world.player.position.y
        for _ in 0..<Self.mostPictures {
            if world.nextLocation != nil || world.resultsScreen != nil { return true }
            if world.gameOver != nil { return false }

            if world.script == nil, !world.isFrozen, canRescue {
                CybilRescueTests.approach(&world)
                try CybilRescueTests.treat(&world)
            }

            let isFighting = boss.map { $0.healthQ12 != 0 } ?? false, isRolling = world.staffRoll != nil
            hasSeenNames = hasSeenNames || isRolling
            let isFalling = world.player.position.y != height
            height = world.player.position.y
            quiet = world.script == nil && !isFighting && !isRolling && !isFalling ? quiet + 1 : 0
            if quiet > Self.quietPictures { return true }

            tick()
        }
        return false
    }

    private mutating func climb() {
        let goesDown = flags.contains(Self.hasSeenLight)
        for _ in 0..<Self.stairPictures where world.script == nil && world.nextLocation == nil {
            let way = world.player.groundPosition - Self.stairs, angle = atan2(way.x, -way.y)
            // The way ends at the top with the scene there, and beside the stairs in another room.
            guard simd_length(way) < 2 * Self.stairRadius else { return }
            if goesDown && flags.contains(Self.isAtFoot) && angle > Self.stairCorner { return }

            let next = angle + (goesDown ? Self.stairLead : -Self.stairLead)
            let goal = Self.stairs + SIMD2(sin(next), -cos(next)) * Self.stairRadius
            let turn = (goal - world.player.groundPosition).yaw - world.player.yaw, error = atan2(sin(turn), cos(turn))
            var controls = Set<Control>()
            if abs(error) < Self.straight { controls.insert(.forward) }
            if abs(error) > Self.exact { controls.insert(error > 0 ? .right : .left) }
            tick(controls)
        }
    }
}
