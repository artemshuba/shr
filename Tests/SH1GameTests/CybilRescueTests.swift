import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// The other end of the fight on the merry-go-round, from the inventory to the empty tent.
@Suite(.needsDisc)
struct CybilRescueTests {
    private static func carousel() throws -> World {
        World(
            map: try TestDisc.map(.carousel, loadStory: false), combatAssets: try TestDisc.combatAssets(),
            rules: CombatRules(difficulty: .normal, opponents: .monsterCybil))
    }

    private static func run(_ world: inout World, _ ticks: Int = 60) {
        for _ in 0..<ticks { world.advance(seconds: 1 / 120, controls: [], running: false) }
    }

    /// Puts Harry on a side of Cybil, so many metres away.
    static func approach(_ world: inout World, by distance: Float = 0.6) {
        guard let boss = world.cybil?.position else { return }

        world.player.place(at: [boss.x + distance, boss.z], facing: 0, collision: world.collision)
    }

    /// Cross is also one of the buttons for enter.
    private static func hold(_ world: inout World, _ button: MenuButton, _ isDown: Bool) {
        world.menuKey(button, down: isDown)
        if button == .action { world.menuKey(.enter, down: isDown) }
    }

    private static func press(_ world: inout World, _ button: MenuButton) {
        hold(&world, button, true)
        run(&world, 4)
        hold(&world, button, false)
        run(&world)
    }

    /// Opens the inventory and uses the Aglaophotis.
    static func treat(_ world: inout World) throws {
        press(&world, .inventory)
        let count = try #require(world.inventoryScreen).inventory.slotCount
        for _ in 0..<count where world.inventoryScreen.flatMap({ $0.item(at: $0.selected) }) != .unknownLiquid {
            press(&world, .right)
        }
        #expect(world.inventoryScreen.flatMap { $0.item(at: $0.selected) } == .unknownLiquid)
        press(&world, .action)
        hold(&world, .action, true)
        run(&world, 4)
        hold(&world, .action, false)
    }

    /// Uses it from beside Cybil, and stops in the first tick of the scene.
    private static func rescue() throws -> World {
        var world = try carousel()
        run(&world, 30)
        approach(&world)
        try treat(&world)
        for _ in 0..<240 where world.carousel?.rescue == nil { run(&world, 1) }
        return world
    }

    /// Runs until a step of the scene begins.
    private static func wait(for step: Int, in world: inout World) {
        for _ in 0..<(120 * 120) {
            guard let rescue = world.carousel?.rescue, rescue.stepNumber < step else { return }

            run(&world, 1)
        }
    }

    /// What a player sees and hears of the scene.
    private struct Impression {
        var ticks = 0, drops = 0, puffs = 0
        var steps = Set<Int>(), voices = Set<Int>(), subtitles = Set<String>()
        /// For how many ticks the parasite is there, and for how many its smoke is at the origin of the map.
        var parasite = 0, away = 0
        var tint = SIMD3<Int>.zero, turns = Set<SIMD4<Float>>()

        mutating func note(_ world: World) {
            ticks += 1
            drops += world.combat?.effects.sprites.contains { $0.isLiquid } == true ? 1 : 0
            let fumes = world.combat?.effects.fumes ?? []
            puffs = max(puffs, fumes.count)
            away += !fumes.isEmpty && fumes.allSatisfy { simd_length($0.point) < 10 } ? 1 : 0
            parasite += world.combat?.enemies.contains { $0 is Parasite && $0.figure != nil } == true ? 1 : 0
            voices.formUnion(world.voiceCue.map { [$0] } ?? [])
            subtitles.formUnion(world.subtitle.map { [$0] } ?? [])
        }

        mutating func noteTent(_ world: World) {
            tint = world.tint == .zero ? tint : world.tint
            turns.formUnion(world.movingParts.first { $0.kind == .carouselWall }.map { [$0.rotation.vector] } ?? [])
        }
    }

    /// From the inventory to the empty tent. Its parts are functions of their own, because every expectation keeps a
    /// copy of the world on the stack.
    @Test func aglaophotisSavesCybil() throws {
        var world = try Self.rescue()
        Self.checkBeginning(world)
        Self.check(try Self.watch(&world))
        Self.checkEnd(world)
        Self.checkTent(&world)
    }

    private static func checkBeginning(_ world: World) {
        #expect(world.inCutscene && world.events.flags.contains(448) && world.cybil?.isAlive == false)
        #expect(world.sceneItem?.name == "BOTL" && world.combat?.showsWeapon == false && world.borderOpacity == 1)
    }

    private static func watch(_ world: inout World) throws -> Impression {
        var impression = Impression()
        while let scene = world.carousel?.rescue, impression.ticks < 120 * 120 {
            impression.steps.insert(scene.stepNumber)
            run(&world, 1)
            impression.note(world)
            guard let scene = world.carousel?.rescue else { break }

            try check(world, in: scene)
            if scene.isEmpty { impression.noteTent(world) }
        }
        return impression
    }

    /// One picture of the scene.
    private static func check(_ world: World, in scene: CybilRescueScene) throws {
        #expect(world.camera.position == scene.shot.eye)
        #expect(world.combat?.night?.lamp?.position == scene.lamp.position)
        #expect(world.combat?.night?.hasFlare == !scene.isEmpty)
        if scene.isEmpty {
            #expect(world.hidesHarry && world.cybil == nil && world.parts.isEmpty)
        } else if scene.stepNumber > 0 {
            let boss = try #require(world.cybil?.position)
            #expect(simd_distance(boss, scene.cybilPlace.position) < 0.01)
        }
    }

    private static func check(_ seen: Impression) {
        // 98 s at the pace of its timer and its texts, and the way of the disc to 22 voices.
        #expect((120 * 112...120 * 115).contains(seen.ticks), "\(seen.ticks)")
        #expect(seen.steps.isSuperset(of: 17...28) && seen.voices == Set(0..<23))
        #expect(seen.subtitles.count == 21, "\(seen.subtitles.count)")
        #expect(seen.drops > 20 && seen.puffs > 10 && seen.parasite > 120 * 5)
        #expect(seen.tint == [0, 1, 6] && seen.turns.count > 1000)
        // For one frame of 25 Hz the smoke is at the origin of the map, about 100 m from the two.
        #expect((4...5).contains(seen.away), "\(seen.away)")
    }

    private static func checkEnd(_ world: World) {
        #expect(world.events.flags.isSuperset(of: [448, 449, 450, 462]) && !world.events.flags.contains(446))
        #expect(!world.inCutscene && world.cybil == nil && !world.hidesHarry && world.combatStatus?.isOver == true)
        #expect(world.combat?.effects.fumes.isEmpty == true && world.tint == .zero && world.sceneItem == nil)
        #expect(simd_distance(world.player.position, [16.03, 0, -101.86]) < 0.05)
    }

    private static func checkTent(_ world: inout World) {
        run(&world, 240)
        #expect(world.blackOpacity == 0 && world.borderOpacity == 0 && world.combat?.showsWeapon == true)
        #expect(world.combat?.night?.lamp == nil && world.combat?.injury.dead == false)

        // The merry-go-round goes on without her, and the wheelchair does not come back.
        let turn = world.movingParts.first { $0.kind == .carouselWall }?.rotation
        run(&world, 60)
        #expect(world.movingParts.first { $0.kind == .carouselWall }?.rotation != turn && world.parts.isEmpty)
    }

    /// `Inventory_ItemUse`: 0.7 m to her, and Harry has to be free.
    @Test func aglaophotisNeedsCybilWithinReach() throws {
        var world = try Self.carousel()
        #expect(world.parts == [.carouselChair])
        Self.run(&world, 30)
        #expect(!world.canTreatCybil)
        for (distance, reaches) in [(0.69, true), (-0.69, true), (0.71, false), (-0.71, false)] as [(Float, Bool)] {
            Self.approach(&world, by: distance)
            #expect(world.canTreatCybil == reaches, "\(distance)")
        }

        // From too far away the inventory refuses it, and Harry keeps it.
        Self.approach(&world, by: 1.5)
        try Self.treat(&world)
        Self.run(&world, 240)
        #expect(!world.events.flags.contains(448) && world.carousel?.rescue == nil)
        #expect(world.belongings.counts[.unknownLiquid] == 1)

        Self.approach(&world)
        world.encounter?.scene.injury.recover(to: 0, healing: 0)
        #expect(!world.canTreatCybil)
    }

    /// A press leads to a short fade in every step but the fades. What the two would still say is not heard.
    @Test(arguments: [2, 5, 9, 13, 19, 23, 26]) func rescueCanBeSkipped(step: Int) throws {
        var world = try Self.rescue()
        Self.wait(for: step, in: &world)
        #expect(world.carousel?.rescue?.stepNumber == step)
        // The picture still comes back from the inventory in the first one.
        Self.run(&world, step == 2 ? 60 : 0)
        world.skipCutscene()
        var ticks = 0, stops = Set<Int>()
        while world.inCutscene, ticks < 240 {
            Self.run(&world, 1)
            ticks += 1
            #expect(world.subtitle == nil)
            stops.formUnion(world.sceneSounds.filter { $0.order == .stops }.map(\.cue.rawValue))
        }
        #expect((38...46).contains(ticks) && stops.isSuperset(of: [1624, 1625]), "\(ticks) \(stops)")
        #expect(world.events.flags.isSuperset(of: [449, 450]) && world.cybil == nil)
        // Only the end of the scene takes the wheelchair away.
        #expect(world.parts.isEmpty == (step > 21))
        #expect(simd_distance(world.player.position, [16.03, 0, -101.86]) < 0.05)
    }

    @Test func fadeOfTheRescueCannotBeSkipped() throws {
        var world = try Self.rescue()
        Self.wait(for: 20, in: &world)
        world.skipCutscene()
        Self.run(&world, 2)
        #expect(world.carousel?.rescue?.stepNumber == 20)
    }

    /// The host may leave a scene for the free camera at any moment.
    @Test func explorationEndsTheRescue() throws {
        var world = try Self.rescue()
        Self.wait(for: 9, in: &world)
        world.finishForExploration()
        #expect(!world.inCutscene && world.cybil == nil && world.parts.isEmpty && world.blackOpacity == 0)
        #expect(world.events.flags.isSuperset(of: [449, 450, 462]))
        #expect(world.combat?.enemies.contains { $0.figure != nil } == false)
        Self.run(&world, 1)
        // The voice of the parasite ends with the next update.
        #expect(world.sceneSounds.filter { $0.order == .stops }.map(\.cue.rawValue).sorted() == [1624, 1625])
    }

    /// A new fight has the chair, the bottle and Cybil again.
    @Test func fightRestartsAfterTheRescue() throws {
        var world = try Self.rescue()
        Self.wait(for: 23, in: &world)
        world.reset()
        #expect(!world.inCutscene && world.cybil?.isAlive == true && world.parts == [.carouselChair])
        #expect(world.belongings.counts[.unknownLiquid] == 1 && !world.events.flags.contains(448))
        #expect(world.tint == .zero && !world.hidesHarry && world.subtitle == nil)
        Self.run(&world, 120)
        #expect(!world.inCutscene && world.combat?.effects.fumes.isEmpty == true)
    }

    /// The Aglaophotis also works after Cybil has thrown her pistol away.
    @Test func aglaophotisWorksWithoutThePistol() throws {
        var world = try Self.carousel()
        for _ in 0..<(120 * 30) where world.carousel?.isInScene != true {
            world.encounter?.scene.direct(MonsterCybil.self) { $0.hit(300 * 4096) }
            Self.run(&world, 1)
        }
        while world.inCutscene { Self.run(&world, 1) }
        #expect(world.events.flags.contains(445))
        Self.run(&world, 30)
        Self.approach(&world)
        try Self.treat(&world)
        for _ in 0..<240 where world.carousel?.rescue == nil { Self.run(&world, 1) }
        #expect(world.carousel?.rescue != nil)
    }

    /// Other arenas have no menus, and this one keeps nothing.
    @Test func onlyTheMerryGoRoundOpensTheInventory() throws {
        var world = try Self.carousel()
        Self.run(&world, 30)
        #expect(world.hasMenus && !world.canOpenSavedGames)
        let status = world.combatStatus
        Self.press(&world, .inventory)
        #expect(world.isMenuOpen)
        Self.press(&world, .inventory)
        Self.run(&world)
        #expect(
            !world.isMenuOpen && world.combatStatus?.unlimited == status?.unlimited
                && world.combatStatus?.rounds == status?.rounds)

        let roof = World(
            map: try TestDisc.map(.roof, loadStory: false), combatAssets: try TestDisc.combatAssets(),
            rules: CombatRules(difficulty: .normal, opponents: .floatstinger))
        #expect(!roof.hasMenus && roof.belongings.counts[.unknownLiquid] == nil)
    }
}
