import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// The hospital where it differed from the running original.
@Suite(.needsDisc)
struct HospitalTests {
    private static let picture = 1.0 / 25
    /// No flag of the game. It starts a scene by itself.
    private static let starter = 1600
    /// The blood pack lies on the floor of the storeroom.
    private static let fedWormsFlag = 250
    /// Alessa comes by herself without it.
    private static let seenAlessaFlag = 237
    /// The storeroom of MAP3_S03.
    private static let storeroom = SIMD2<Float>(-139.7, -60.5)

    /// The scene in the lift, function 5 of MAP3_S02, lets the world go at four fifths of its pace. Alessa walks from
    /// metal to concrete, and both feet of the original land after 55 and 68 blanks by turns.
    @Test func alessaWalksAtThePaceOfTheScene() throws {
        /// A foot of hers, and the picture in which it lands.
        struct Step { let sound, picture: Int }

        var walker = try StoryWalker(Location(MapName(3, 2)), at: [59.1, -99])
        try start(slot: 5, in: &walker)
        var steps = [Step](), paces = Set<Double>()
        play(&walker) { world, picture in
            steps += world.sceneSounds.map { Step(sound: $0.cue.rawValue, picture: picture) }
                .filter { [1311, 1332].contains($0.sound) }
            if case .program(let scene) = world.script, !scene.holdsTime { paces.insert(world.visit?.pace ?? 0) }
        }

        #expect(steps.map(\.sound) == [1332, 1332, 1311, 1311, 1311, 1311])
        // Pictures of two blanks.
        let gaps = zip(steps.dropFirst(), steps).map { $0.picture - $1.picture }
        #expect(gaps.allSatisfy { (26...36).contains($0) }, "\(gaps)")
        #expect(paces.contains { abs($0 - 0.8) < 0.01 })
    }

    /// Alessa in the lift of MAP3_S02 and Lisa in MAP4_S04 are shown out of focus, but not the world around them.
    @Test(arguments: [(3, 2, 5), (4, 4, 3)])
    func visionsAreOutOfFocus(chapter: Int, section: Int, slot: Int) throws {
        var walker = try StoryWalker(
            Location(MapName(chapter, section)), at: [59.1, -99], flags: [Self.seenAlessaFlag])
        try start(slot: slot, in: &walker)
        #expect(!walker.world.isSoft)

        var pictures = 0, soft = 0
        play(&walker) { world, _ in
            guard world.script != nil else { return }

            pictures += 1
            soft += world.isSoft ? 1 : 0
        }
        // Nothing is drawn while a file loads or a menu is open.
        #expect(pictures > 50 && soft >= pictures - 2, "\(soft) of \(pictures)")
        walker.world.advance(seconds: Self.picture, controls: [], running: false)
        #expect(!walker.world.isSoft)
    }

    /// Map_WorldObjectsUpdate of MAP3_S03 puts the pools down once for each time Harry comes to the storeroom.
    @Test(arguments: [false, true])
    func storeroomHasItsPools(hasFedWorms: Bool) throws {
        var walker = try StoryWalker(
            Location(MapName(3, 3)), at: Self.storeroom, flags: hasFedWorms ? [Self.fedWormsFlag] : [])
        for _ in 0..<50 { walker.world.advance(seconds: Self.picture, controls: [], running: false) }

        let pools = try #require(walker.world.combat).effects.pools
        #expect(pools.map(\.radius).sorted() == (hasFedWorms ? [40, 72, 100, 110] : [40, 72]))
        #expect(pools.allSatisfy { $0.isOfMap && $0.palette == 0 })
    }

    /// GameBoot_NpcInit clears the blood that the enemies have left, but not the pools of the map.
    @Test func roomsForgetTheBloodOfEnemies() throws {
        var walker = try StoryWalker(Location(MapName(3, 3)), at: Self.storeroom)
        for _ in 0..<10 { walker.world.advance(seconds: Self.picture, controls: [], running: false) }
        walker.world.encounter?.scene.affect {
            $0.effects.spill(at: [Self.storeroom.x, 1, Self.storeroom.y], isLiquid: false, random: &$0.random)
        }
        walker.world.advance(seconds: Self.picture, controls: [], running: false)
        #expect(try #require(walker.world.combat).effects.sprites.isEmpty == false)

        let door = try #require(
            walker.world.map.events.first { if case .room = $0.target { true } else { false } })
        walker.world.changeRoom(through: door)
        walker.world.player.place(at: Self.storeroom, facing: 0, collision: walker.world.collision)
        walker.world.advance(seconds: Self.picture, controls: [], running: false)
        let effects = try #require(walker.world.combat).effects
        #expect(effects.sprites.isEmpty && effects.pools.count >= 2)
    }

    // MARK: - Playing

    /// Starts the scene of a function as soon as the world goes on.
    private func start(slot: Int, in walker: inout StoryWalker) throws {
        for _ in 0..<30 { walker.world.advance(seconds: Self.picture, controls: [], running: false) }
        let row = try #require(walker.world.visit?.story.events.first { $0.slot == slot })
        let event = MapEvent(
            row: row.row, requiredFlag: Self.starter, completeFlag: row.completeFlag,
            transitionFlags: row.transitionFlags, target: row.target, trigger: .tick, activation: .automatic,
            sound: row.sound, song: row.song)
        // A scene that has been seen would not begin.
        let flags = walker.world.events.flags.subtracting([row.completeFlag])
        walker.world.play([event], flags: flags.union([Self.starter]))
    }

    /// Plays the scene to its end, and turns its pages.
    private func play(_ walker: inout StoryWalker, watch: (World, Int) -> Void) {
        var hasBegun = false
        for picture in 0..<5000 {
            if hasBegun && picture.isMultiple(of: 25) { walker.world.interact() }
            walker.world.advance(seconds: Self.picture, controls: [], running: false)
            if walker.world.script != nil {
                hasBegun = true
                walker.world.events.clearFlag(Self.starter)
            }
            watch(walker.world, picture)
            if hasBegun && walker.world.script == nil { return }
        }
        Issue.record("The scene does not end.")
    }
}
