import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// Harry goes over an edge: down by a floor in the centre of the town, and into the pit of the mall.
@Suite(.needsDisc)
struct PlayerFallTests {
    /// The centre of the town.
    private static let centre = Location(MapName(4, 2))
    /// Where he stands, and the edge that he goes to.
    private static let ledge = SIMD2<Float>(-109.74, -96.6), pit = SIMD2<Float>(123.6, 95.8)
    private static let fromLedge: Float = 0, toPit = Float.pi / 2
    /// How much lower the floor under the ledge is, in metres.
    private static let ledgeHeight: ClosedRange<Float> = 2.9...3
    /// The scenes of the mall are over.
    private static let mallFlags: Set<Int> = [320, 321, 323, 324, 325, 326, 327]
    private static let forwardKeys = 387...417, backwardKeys = 418...456

    @Test func ledgeThrowsHarryDown() throws {
        var fall = try Fall(in: Self.centre, from: Self.ledge, yaw: Self.fromLedge)
        let height = fall.world.player.position.y
        #expect(fall.play(for: 5, [.forward]) { $0.injury?.falls != nil })
        #expect(fall.injury?.falls == .forward)

        #expect(fall.play(for: 1, [.forward]) { $0.key.map(Self.forwardKeys.contains) == true })
        #expect(fall.play(for: 3) { $0.injury?.falls == nil })
        #expect(fall.gasps == 1)
        #expect(fall.injury?.health == PlayerInjury.fullHealth && fall.injury?.animation == nil)
        #expect(Self.ledgeHeight.contains(height - fall.world.player.position.y))
    }

    @Test func wayBackEndsOnHisBack() throws {
        var fall = try Fall(in: Self.centre, from: Self.ledge, yaw: Self.fromLedge + .pi)
        #expect(fall.play(for: 5, [.backward]) { $0.injury?.falls != nil })
        #expect(fall.injury?.falls == .backward)
        #expect(fall.play(for: 1) { $0.key.map(Self.backwardKeys.contains) == true })
        #expect(fall.play(for: 3) { $0.injury?.falls == nil })
        #expect(fall.gasps == 1 && fall.injury?.dead == false)
    }

    /// PlayerState_None starts with the link to HarryAnim_Idle, 0.2 s. The running original walks on just as late.
    @Test func harryStandsUpBeforeHeWalksOn() throws {
        var fall = try Fall(in: Self.centre, from: Self.ledge, yaw: Self.fromLedge)
        fall.play(for: 5, [.forward]) { $0.injury?.falls != nil }
        #expect(fall.play(for: 3, [.forward]) { $0.injury?.falls == nil })
        #expect(fall.world.player.leftReaction != nil)
        #expect(fall.world.player.previous?.frame == Self.forwardKeys.upperBound)

        let place = fall.world.player.groundPosition
        fall.play(for: 0.18, [.forward]) { _ in false }
        #expect(fall.world.player.groundPosition == place && fall.world.player.leftReaction != nil)
        #expect(fall.play(for: 0.2, [.forward]) { $0.world.player.groundPosition != place })
        #expect(fall.world.player.leftReaction == nil)
    }

    /// Nothing happens in the air. He falls as soon as the jump is over.
    @Test func jumpBackMissesTheGround() throws {
        var fall = try Fall(in: Self.centre, from: Self.ledge, yaw: Self.fromLedge + .pi)
        #expect(fall.play(for: 1, [.backward], running: true) { $0.world.player.motor?.state == .jumpBack })
        #expect(fall.play(for: 2) { $0.injury?.falls != nil || $0.world.player.motor?.state != .jumpBack })
        #expect(fall.injury?.falls == .backward && fall.injury?.momentum == .missedJump)
        #expect(fall.play(for: 3) { $0.injury?.falls == nil })
        #expect(fall.gasps == 1 && fall.injury?.dead == false)
    }

    @Test func nobodyComesOutOfThePit() throws {
        var fall = try Fall(in: .mall, from: Self.pit, yaw: Self.toPit, flags: Self.mallFlags)
        #expect(fall.play(for: 5, [.forward]) { $0.injury?.falls != nil })
        // The gasp comes on the ground, and only at the end of the fall is it the last one.
        #expect(fall.play(for: 3) { $0.gasps == 1 })
        #expect(fall.world.player.position.y < -PlayerFall.deadlyDepth && fall.injury?.dead == false)
        #expect(fall.play(for: 3) { $0.injury?.dead == true })
        #expect(fall.play(for: 10) { $0.world.gameOver != nil })
    }

    @Test func fallTurnsWithHisWay() {
        #expect(PlayerFall(way: 0, facing: 0) == .forward)
        #expect(PlayerFall(way: 1023, facing: 0) == .forward && PlayerFall(way: 1024, facing: 0) == .backward)
        #expect(PlayerFall(way: 3071, facing: 0) == .backward && PlayerFall(way: 3072, facing: 0) == .forward)
        #expect(PlayerFall(way: -1, facing: 4095) == .forward)
    }

    /// He crouches as he lands, and is up again at the end.
    @Test func volumeFollowsTheKeys() {
        let standing = PlayerThrow.Body.standing
        for (fall, keys) in [(PlayerFall.forward, Self.forwardKeys), (.backward, Self.backwardKeys)] {
            let tops = keys.map { fall.body(at: $0).top }
            #expect(tops.max() ?? standing.top > -2300)
            #expect(fall.body(at: keys.upperBound) == standing)
            #expect(fall.body(at: keys.upperBound + 1) == standing)
        }
    }
}

/// A walk to an edge, with nobody else around.
private struct Fall {
    private static let rate = 60.0

    var world: World
    private(set) var gasps = 0

    var injury: PlayerInjury? { world.encounter?.scene.injury }
    var key: Int? { injury?.animation.flatMap { $0.active ? $0.key : nil } }

    init(in location: Location, from place: SIMD2<Float>, yaw: Float, flags: Set<Int> = []) throws {
        let save = StorySave(
            flags: flags, position: place, yaw: yaw, belongings: Belongings(), condition: StoryCondition())
        world = World(
            map: try TestDisc.map(location), combatAssets: try TestDisc.combatAssets(), isPractice: false,
            arrival: save)
        play(for: 3) { $0.world.script == nil && $0.world.screen.isClear }
        world.player.place(at: place, facing: yaw, collision: world.collision)
    }

    @discardableResult
    mutating func play(
        for seconds: Double, _ controls: Set<Control> = [], running: Bool = false, until isDone: (Fall) -> Bool
    ) -> Bool {
        for _ in 0..<Int(seconds * Self.rate) {
            if isDone(self) { return true }

            world.advance(seconds: 1 / Self.rate, controls: controls, running: running)
            gasps += world.combat?.sounds.count { $0.sample == .cue(.gasp) } ?? 0
        }
        return isDone(self)
    }
}
