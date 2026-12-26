import SH1TestSupport
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// The resort area of the other world with its lighthouse and the sewer behind it, MAP6_S00, MAP6_S02 and MAP6_S03,
/// where they differed from the running original.
@Suite(.needsDisc)
struct OtherResortTests {
    /// Harry has seen how the resort changes, and is on the lighthouse.
    private static let changed = 402, onTop = 409
    /// The way out of the sewer lies open.
    private static let sewerOpen: Set<Int> = [431, 432]

    // MARK: - Resort

    /// func_800EC4B4 draws the ground that changes, and sharedFunc_800D0B18_0_s00 begins the rain.
    @Test func snowTurnsIntoRainAsTheGroundChanges() throws {
        var walker = try StoryWalker(.otherResort, at: [-20, 120])
        var snowy = Set<Int>(), rainy = Set<Int>(), painted = Set<Int>()
        walker.playScene { world, _ in
            guard case .program = world.script, let step = world.visit?.program.step else { return }

            if !world.snowflakes.isEmpty { snowy.insert(step) }
            if !world.raindrops.isEmpty { rainy.insert(step) }
            if let ground = world.paintedGround {
                #expect(ground.look == .changing)
                painted.insert(step)
            }
        }
        // The last flakes fall between the first drops.
        #expect(snowy.min() == 1 && snowy.count < rainy.count && !snowy.isDisjoint(with: rainy))
        #expect(!rainy.contains(1) && rainy.max() == painted.max() && painted.min() == 1)
        #expect(walker.world.visit?.program.failures == 0)

        walker.wait(pictures: 250)
        #expect(walker.flags.contains(Self.changed) && walker.world.paintedGround == nil)
        #expect(walker.world.snowflakes.isEmpty && !walker.world.raindrops.isEmpty)
    }

    // MARK: - Lighthouse

    /// func_800D2364 draws the sign around Harry and Alessa.
    @Test func signShinesOnTheLighthouse() throws {
        var walker = try StoryWalker(.lighthouse, at: [60, 20], flags: [Self.onTop])
        try walker.start(slot: 3)
        var counts = Set<Int>(), trails = Set<Afterimage>(), dark = 0
        walker.playScene { world, _ in
            guard case .program = world.script else { return }

            if let ground = world.paintedGround, ground.look == .light {
                counts.insert(ground.faces.count)
            } else {
                dark += 1
            }
            world.afterimage.map { _ = trails.insert($0) }
        }
        #expect(dark == 0 && (counts.min() ?? 0) > 100 && counts.count > 10, "\(dark) \(counts.sorted())")
        // The last picture shines through all of it, and begins anew with each cut.
        #expect(trails.isSubset(of: [.fades, .restarts]) && trails.count == 2)
        #expect(walker.world.visit?.program.failures == 0)

        // The sign stays.
        walker.wait(pictures: 50)
        #expect(walker.world.paintedGround?.faces.isEmpty == false)
    }

    /// The visitors take Harry with them, and the names fly into the sky: func_800D0500.
    @Test func visitorsMoveInTheirPictures() throws {
        /// The numbers of the files with the moving parts and with the letters.
        let visitors = 2038, letters = 1849
        var walker = try StoryWalker(.lighthouse, at: [60, 20], flags: [460, 469])
        try walker.start(slot: 5)
        var seen = [Int: Set<[Int]>]()
        for _ in 0..<2600 {
            walker.wait(pictures: 1)
            guard let program = walker.world.visit?.program, let picture = walker.world.picture else { continue }

            seen[program.step, default: []].insert(picture.faces.map(\.file))
        }
        // One picture that stays as it is, one with a flame, and the ships, before the star of their light.
        #expect(seen[12] == [[]] && seen[14] == [[visitors]] && seen[21] == [[]])
        #expect(seen[24] == [[visitors], [visitors, visitors]])

        // The letters lie over the star.
        let names = try #require(seen[25])
        #expect(names.contains { $0.count > 100 })
        for files in names where files.contains(visitors) {
            #expect(files.first == visitors && files.dropFirst().allSatisfy { $0 == letters })
        }
    }

    // MARK: - Sewer

    /// Map_WorldObjectsUpdate puts two Hanged Scratchers behind Harry, but only while he cannot see
    /// Vw_AabbVisibleInScreenCheck.
    @Test func scratchersComeFromBehind() throws {
        /// `EventFlag_439` and `Chara_Spawn`.
        let ambush = 439, places: [SIMD2<Float>] = [[42.2, -20.9], [41.1, -19]]
        for (x, isAmbushed) in [(Float(47), false), (52, true)] {
            var walker = try StoryWalker(.otherSewer, at: [x, -20], flags: Self.sewerOpen)
            walker.wait(pictures: 2)
            let found = walker.world.encounter?.scene.enemies.compactMap { $0 as? HangedScratcher } ?? []
            #expect(walker.flags.contains(ambush) == isAmbushed)
            for place in places {
                let isHere = found.contains { enemy in
                    let at = CombatSpace.native(enemy.position)
                    return simd_distance(SIMD2(Float(at.x), Float(at.z)) / 4096, [place.x, -place.y]) < 0.5
                }
                #expect(isHere == isAmbushed, "\(x) \(place)")
            }
        }
    }
}
