import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// Which enemies the story brings on EASY, NORMAL and HARD, as measured on PAL SLES-01514 in PCSX-Redux.
@Suite(.needsDisc)
struct DifficultyTests {
    /// The spawn table of a map as Harry comes in.
    struct Table: Sendable {
        let map: MapName
        /// On the axes of the original.
        let place: SIMD2<Float>
        var flags = Set<Int>()
        let difficulty: CombatDifficulty
        let slots: Int
        /// Those that hold an enemy for this difficulty.
        let rows: [ClosedRange<Int>]
    }

    private static let tables = [
        Table(map: MapName(1, 0), place: school, difficulty: .easy, slots: 5, rows: [2...2, 4...8, 16...18]),
        Table(map: MapName(1, 0), place: school, difficulty: .normal, slots: 5, rows: [2...9, 16...18]),
        Table(map: MapName(1, 0), place: school, difficulty: .hard, slots: 5, rows: [2...13, 16...18]),
        Table(map: MapName(2, 2), place: town, difficulty: .easy, slots: 2, rows: [2...2, 4...8, 16...17, 19...24]),
        Table(map: MapName(2, 2), place: town, difficulty: .normal, slots: 3, rows: [2...2, 4...8, 16...24]),
        Table(map: MapName(2, 2), place: town, difficulty: .hard, slots: 4, rows: [0...8, 16...24]),
        Table(
            map: MapName(5, 0), place: sewer, difficulty: .easy, slots: 3,
            rows: [3...5, 7...10, 15...15, 18...19, 21...22, 26...27]),
        Table(
            map: MapName(5, 0), place: sewer, difficulty: .normal, slots: 4, rows: [3...5, 7...10, 15...23, 26...28]),
        Table(map: MapName(5, 0), place: sewer, difficulty: .hard, slots: 4, rows: [3...5, 7...10, 15...22, 24...28]),
        Table(map: MapName(7, 2), place: nowhere, flags: [529], difficulty: .easy, slots: 5, rows: [0...3, 6...6]),
        Table(map: MapName(7, 2), place: nowhere, flags: [529], difficulty: .normal, slots: 5, rows: [0...3, 6...8]),
        Table(
            map: MapName(7, 2), place: nowhere, flags: [529], difficulty: .hard, slots: 5,
            rows: [0...3, 6...10, 12...14]),
    ]
    private static let school = SIMD2<Float>(-19.1, -55.3), town = SIMD2<Float>(-10, -110)
    private static let sewer = SIMD2<Float>(-21.2, -12.3), nowhere = SIMD2<Float>(-179.5, -57.7)

    @Test(arguments: tables)
    func mapBringsItsEnemies(_ table: Table) throws {
        let walker = try StoryWalker(
            Location(table.map), at: table.place * [1, -1], flags: table.flags, difficulty: table.difficulty)
        let enemies = try #require(walker.world.visit?.program.enemies)
        let rows = enemies.rows.filter { $0.difficulty <= table.difficulty.rawValue }.map(\.row)
        #expect(
            enemies.slots == table.slots && rows == table.rows.flatMap(Array.init), "\(table.map) \(table.difficulty)")
    }

    /// Every map has its own copy of the Mumbler. That of the lower sewer makes no noise on the radio, and has half as
    /// much health again except on EASY.
    @Test func mumblersFollowTheirMap() throws {
        let assets = try TestDisc.combatAssets()
        for map in StalkerMap.allCases where map.species == .mumbler && map != .map0S00 {
            let name = try #require(Location.all.first { $0.name.id == map.rawValue }?.name)
            #expect(assets.mumbler(in: name).map == map)

            for difficulty in [CombatDifficulty.easy, .normal, .hard] {
                let mumbler = Stalker(
                    at: .zero, yaw: 0, spawn: .hunting, difficulty: difficulty, assets: assets.mumbler(in: name))
                let usual = difficulty == .hard ? 600 : 350
                let health = map == .map6S03 && difficulty != .easy ? usual * 3 / 2 : usual
                #expect(mumbler.healthQ12 == health * 4096, "\(map) \(difficulty)")
                #expect(mumbler.isSilentOnRadio == (map == .map6S03))
            }
        }
    }

    /// `g_RngSeed` does not begin anew with a map, so no visit is like the one before.
    @Test func randomNumbersGoOnFromMapToMap() throws {
        let location = Location(MapName(2, 2)), place = Self.town * [1, -1]
        var walker = try StoryWalker(location, at: place)
        walker.wait(pictures: 30)
        let before = walker.world.sharedRandom.seed
        #expect(before != CombatRandom().seed)

        let save = walker.world.saveStory(at: place, facing: 0)
        #expect(save.random?.seed == before)
    }
}
