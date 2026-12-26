import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

/// The lock with four discs in MAP5_S01, from Harry in front of it to its picture on the screen.
@Suite(.needsDisc) @MainActor
struct LockPictureTests {
    private static let resort = Location(MapName(5, 1))
    private static let place = SIMD2<Float>(51.811, 57.859), yaw: Float = 0.3927
    /// Pixels to the screen behind the borders.
    private static let projection = 376
    /// The two parts of the frame and four discs, and the glow of eighteen triangles, fourteen squares and two arrows.
    private static let parts = 6, shapes = 34
    /// Units of a turn from one number to the next, and pixels from one disc to the next.
    private static let number = 512, disc = 20

    @Test func buttonsTurnTheDiscs() throws {
        var lock = try Lock(at: Self.place, yaw: Self.yaw, in: Self.resort)
        let first = try #require(lock.play(for: 4) { _ in true })
        #expect(first.projection == Self.projection)
        #expect(first.things.count == Self.parts && first.shapes.count == Self.shapes)
        // It comes out of the dark.
        #expect(first.things.allSatisfy { $0.light.color.max() < 64 })
        let lit = try #require(lock.play(for: 4) { $0.things.allSatisfy { $0.light.color == SIMD3(repeating: 255) } })

        let arrow = try #require(lit.arrow)
        let lower = try #require(lock.play(for: 1, [.backward]) { $0.arrow != arrow }?.arrow)
        #expect(lower == arrow + Self.disc)

        let turned = try #require(lock.play(for: 2, [.left]) { zip($0.turns, lit.turns).contains { $0 != $1 } })
        #expect(turned.shapes.count == Self.shapes)
        let rested = try #require(lock.play(for: 2) { $0.turns.allSatisfy { $0.isMultiple(of: Self.number / 2) } })
        #expect(zip(rested.turns, lit.turns).count { $0 != $1 } == 1)
    }

    @Test func pictureHasTheLockAndItsArrows() throws {
        var lock = try Lock(at: Self.place, yaw: Self.yaw, in: Self.resort)
        let things = try #require(lock.play(for: 8) { $0.things.allSatisfy { $0.light.color.x == 255 } })
        let painter = ScenePainter(try #require(lock.world.map.story), assets: lock.world.map.menus)
        let picture = try #require(painter.picture(of: StoryPicture(.things(things)), isFine: false))
        func color(_ x: Int, _ y: Int) -> SIMD3<Int> {
            let start = picture.rgba.startIndex + (y * picture.width + x) * 4
            return [Int(picture.rgba[start]), Int(picture.rgba[start + 1]), Int(picture.rgba[start + 2])]
        }

        // Both arrows are yellow, a disc is nearly white, and the glow does not reach the corners.
        for x in [105, 214] { #expect(color(x, 194).x > 200 && color(x, 194).z < 120) }
        #expect(color(150, 200).min() > 120)
        #expect(color(2, 2).max() < 16)
        #expect(painter.picture(of: StoryPicture(.things(things)), isFine: true)?.width == picture.width * 4)
    }
}

/// Harry at a lock.
private struct Lock {
    private static let rate = 30.0

    var world: World

    init(at place: SIMD2<Float>, yaw: Float, in location: Location) throws {
        // Nothing can be found in the dark.
        var condition = StoryCondition()
        condition.isFlashlightOn = true
        let save = StorySave(flags: [], position: place, yaw: yaw, belongings: Belongings(), condition: condition)
        world = World(
            map: try TestDisc.map(location), combatAssets: try TestDisc.combatAssets(), isPractice: false,
            arrival: save)
        while !world.screen.isClear || world.script != nil {
            world.advance(seconds: 1 / Self.rate, controls: [], running: false)
        }
        world.interact()
    }

    /// The first picture that is as wanted.
    mutating func play(
        for seconds: Double, _ controls: Set<Control> = [], until isWanted: (ThingPicture) -> Bool
    ) -> ThingPicture? {
        for _ in 0..<Int(seconds * Self.rate) {
            world.advance(seconds: 1 / Self.rate, controls: controls, running: false)
            if case .things(let things)? = world.picture?.subject, isWanted(things) { return things }
        }
        return nil
    }
}

extension ThingPicture {
    /// The height of the first corner of the arrows.
    fileprivate var arrow: Int? { shapes.first?.corners.first?.point.y }
    fileprivate var turns: [Int] { things.map(\.turn.y) }
}
