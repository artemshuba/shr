import SHCore
import SH1TestSupport
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// What the old town does around Harry, without a scene.
@Suite(.needsDisc)
struct TownTests {
    private static let leftCafe = 146
    private static let bridgePower = 164, chains = 167, brokenLock = 168, cutChain = 169, openGate = 170
    private static let hum = StorySounds.Cue(rawValue: 1482)
    /// In the original's metres.
    private static let gate = SIMD2<Float>(-261, -104), bridge = SIMD2<Float>(-43, 340)
    private static let street = SIMD2<Float>(-100, 300)

    /// A town in which no event can start.
    private static func town(at place: SIMD2<Float>, flags: Set<Int> = []) throws -> World {
        var world = World(
            map: try TestDisc.map(.town), combatAssets: try TestDisc.combatAssets(), isPractice: false)
        world.play([], flags: flags.union([leftCafe]))
        move(&world, to: place)
        run(&world)
        return world
    }

    private static func move(_ world: inout World, to place: SIMD2<Float>) {
        world.player.place(at: [place.x, -place.y], facing: 0, collision: world.collision)
    }

    private static func run(_ world: inout World, seconds: Float = 0.2) {
        for _ in 0..<Int(seconds * 120) { world.advance(seconds: 1 / 120, controls: [], running: false) }
    }

    @Test func gunBreaksThePadlock() throws {
        var world = try Self.town(at: Self.gate, flags: [Self.chains])
        world.encounter?.scene.isArmed = true
        Self.run(&world)
        let isThere = world.encounter?.scene.enemies[Padlock.slot] is Padlock
        #expect(isThere)

        let blow = EnemyDamage(amountQ12: 4096, attack: 32, heading: 0, impulse: .zero)
        world.encounter?.scene.direct(Padlock.self) { $0.take(blow) }
        Self.run(&world)
        let isGone = world.encounter?.scene.enemies[Padlock.slot] is AbsentEnemy
        let isBroken = world.events.flags.contains(Self.brokenLock)
        #expect(isGone && isBroken)
    }

    @Test(arguments: [false, true]) func padlockNeedsAWeaponAndNoChains(isArmed: Bool) throws {
        var world = try Self.town(at: Self.gate, flags: isArmed ? [] : [Self.chains])
        world.encounter?.scene.isArmed = isArmed
        Self.run(&world)
        let isGone = world.encounter?.scene.enemies[Padlock.slot] is AbsentEnemy
        #expect(isGone)
    }

    @Test func chainsLeaveTheGateOneByOne() throws {
        func objects(_ flags: Set<Int>) throws -> Int { try Self.town(at: Self.gate, flags: flags).objects.count }

        #expect(try objects([]) == 4)
        #expect(try objects([Self.cutChain]) == 5)
        #expect(try objects([Self.openGate]) == 1)
    }

    @Test func bridgeHumsOnlyWithPowerAndNearIt() throws {
        var world = try Self.town(at: Self.street, flags: [Self.bridgePower])
        #expect(Self.sounds(of: &world).isEmpty)

        Self.move(&world, to: Self.bridge)
        let near = Self.sounds(of: &world)
        #expect(near.allSatisfy { $0.cue == Self.hum })
        #expect(near.filter { $0.order == .plays }.count == 1)
        #expect(near.count { $0.order == .changes } > 1)

        Self.move(&world, to: Self.street)
        #expect(Self.sounds(of: &world).map(\.order) == [.stops])

        var silent = try Self.town(at: Self.bridge)
        #expect(Self.sounds(of: &silent).isEmpty)
    }

    /// Harry comes to a place in the town with these flags.
    private static func arrival(at place: SIMD2<Float>, flags: Set<Int>) throws -> World {
        let save = StorySave(
            flags: flags, position: place, yaw: 0, belongings: Belongings(), condition: StoryCondition())
        return World(
            map: try TestDisc.map(.town), combatAssets: try TestDisc.combatAssets(), isPractice: false, arrival: save)
    }

    /// Map_WorldObjectsInit: nobody walks the streets before the scene in front of the café is over.
    @Test(arguments: [false, true]) func enemiesWaitForHarry(hasLeftCafe: Bool) throws {
        let flags: Set<Int> = hasLeftCafe ? [Self.leftCafe] : []
        let table = try #require(try Self.arrival(at: .zero, flags: flags).visit).spawner.table
        let home = try #require(table.rows.first { $0.difficulty == 0 }).position

        let world = try Self.arrival(at: home + [5, 0], flags: flags)
        let hasMet = world.encounter?.scene.enemies.contains { !($0 is AbsentEnemy) } == true
        #expect(hasMet == hasLeftCafe)
    }

    /// func_800EE5D0: one of three sets of enemies walks the streets, and each remembers its own dead.
    @Test func streetsHaveThreeSetsOfEnemies() throws {
        let sets = try [172, 173, 174].map { flag in
            try #require(try Self.arrival(at: .zero, flags: [Self.leftCafe, flag]).visit).spawner.table.rows
        }
        #expect(sets.allSatisfy { !$0.isEmpty })
        #expect(sets[0] != sets[1] && sets[1] != sets[2] && sets[0] != sets[2])
    }

    /// The original is done with a picture without the world within one blank of the television instead of two.
    @Test func pictureWithoutTheWorldIsShort() throws {
        var visit = try #require(try Self.town(at: Self.street).visit)
        func pictures(hidesWorld: Bool) -> [Int] {
            (0..<World.hz).compactMap { _ in
                visit.tick(hidesWorld: hidesWorld)
                return visit.frame
            }
        }

        let ordinary = pictures(hidesWorld: false), short = pictures(hidesWorld: true)
        #expect(ordinary == Array(repeating: 162, count: 25))
        #expect(short == Array(repeating: 81, count: 50))
    }

    /// Harry kneels at the papers with keys that only this map has.
    @Test func harryHasTheKeysOfTheTown() throws {
        let map = try TestDisc.map(.town), assets = try TestDisc.combatAssets()
        let keys = try #require(map.heroKeys), kneeling = PoseSample(frame: 957)
        #expect(keys.contains(972) && !keys.contains(973))

        let own = assets.hero.positions(sample: kneeling, story: keys)
        #expect(own != assets.hero.positions(sample: kneeling))
        // The clips of a blow have other numbers here, so they keep coming from the opening.
        #expect(assets.bank(.torso, story: keys) == assets.bank(.torso))
    }

    /// The sounds of the story within a short while.
    private static func sounds(of world: inout World) -> [StorySound] {
        var sounds = [StorySound]()
        for _ in 0..<30 {
            world.advance(seconds: 1 / 120, controls: [], running: false)
            sounds += world.sceneSounds
        }
        return sounds
    }
}
