import SH1TestSupport
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// The hospital that is nowhere, MAP7_S01 and MAP7_S02, where SHR differed from the running original.
@Suite(.needsDisc)
struct NowhereTests {
    private static let firstPart = Location(MapName(7, 1)), secondPart = Location(MapName(7, 2))
    private static let showcase = SIMD2<Float>(-16.6, 60.8), fridge = SIMD2<Float>(18.7, 60.7),
        hiddenRoom = SIMD2<Float>(138.5, 58), panel = SIMD2<Float>(-139.5, 139.5)
    /// The chain of the fridge is off and the ring is not on it, and Harry has found the hidden room.
    private static let openFridge = 553, foundRoom = 550
    /// The bits of the number that Harry has pressed on the first panel begin at 507.
    private static let pressedButton = 508

    /// func_800D8FF8 breaks a pane into particles of the kind that the café has.
    @Test func paneBreaksIntoShards() throws {
        var walker = try StoryWalker(Self.firstPart, at: Self.showcase)
        try walker.start(slot: 18)
        var most = 0, heights = [Float](), lights = Set<SIMD3<Float>>()
        walker.playScene { world, _ in
            let shards = world.particles?.packets.filter { $0.sheet == .glass } ?? []
            most = max(most, shards.count)
            guard !shards.isEmpty else { return }

            let corners = shards.flatMap(\.corners)
            heights.append(corners.map(\.place.y).reduce(0, +) / Float(corners.count))
            lights.formUnion(corners.map(\.light))
            #expect(shards.allSatisfy { $0.corners.count == 4 && !$0.subtracts })
        }
        #expect(most > 20, "\(most)")
        #expect(try #require(heights.last) < #require(heights.first) - 0.3, "\(heights)")
        #expect(lights.allSatisfy { $0.max() > 0 && $0.max() <= 255 })
        #expect(walker.world.visit?.program.failures == 0)
    }

    /// func_800D9C9C draws the button that Harry has pressed, here the second one, with a sprite over the panel.
    @Test func panelShowsThePressedButton() throws {
        var walker = try StoryWalker(Self.firstPart, at: Self.panel, flags: [Self.pressedButton])
        try walker.start(slot: 30, row: 58)
        #expect(walker.play(for: 20) { $0.world.cursor != nil })

        let faces = try #require(walker.world.picture).faces
        #expect(faces.count == 1 && faces[0].blend == .covers && faces[0].light == [128, 128, 128])
        #expect(faces[0].corners.map(\.point) == [[-7, -32], [7, -32], [-7, -18], [7, -18]])
    }

    /// func_800DD2D4 ends in SysState_GameOver, without a wound.
    @Test func fridgeEndsTheGame() throws {
        var walker = try StoryWalker(Self.secondPart, at: Self.fridge, flags: [Self.openFridge])
        try walker.start(slot: 16)
        #expect(walker.play(for: 60) { $0.world.gameOver != nil })
        #expect(walker.play(for: 20) { $0.world.gameOverPicture == .words })
        #expect(walker.world.nextLocation == nil && walker.world.visit?.program.failures == 0)
    }

    /// func_800DE1FC keeps the room as Harry sees it, and later dissolves it into the one of long ago.
    @Test func hiddenRoomDissolves() throws {
        var walker = try StoryWalker(Self.secondPart, at: Self.hiddenRoom, flags: [Self.foundRoom])
        try walker.start(slot: 20)
        var order = [Afterimage](), shares = [Float]()
        walker.playScene { world, _ in
            guard let shown = world.afterimage else { return }

            if case .dissolves(let share) = shown {
                shares.append(share)
            } else if order.last != shown {
                order.append(shown)
            }
        }
        #expect(order.contains(.keeps) && order.contains(.holds), "\(order)")
        #expect(shares.count > 10 && shares.allSatisfy { (0...1).contains($0) })
        #expect(shares.first! > shares.last!, "\(shares)")
        #expect(walker.world.visit?.program.failures == 0)
    }
}
