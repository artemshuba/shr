import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The menus over a world that they stop.
@Suite(.needsDisc)
struct MenuWorldTests {
    /// Ticks that a menu takes at most for a fade and the steps after a press.
    private static let settling = 60
    /// No map knows this event flag.
    private static let spareFlag = 1600

    private static func cafe(after save: StorySave? = nil) throws -> World {
        var world = World(
            map: try TestDisc.map(.cafe), combatAssets: try TestDisc.combatAssets(), isPractice: false, arrival: save)
        world.finishForExploration()
        run(&world, 240)
        return world
    }

    private static func run(_ world: inout World, _ ticks: Int = settling, controls: Set<Control> = []) {
        for _ in 0..<ticks { world.advance(seconds: 1 / 120, controls: controls, running: false) }
    }

    /// Cross is also one of the buttons for enter.
    private static func hold(_ world: inout World, _ button: MenuButton, _ isDown: Bool) {
        world.menuKey(button, down: isDown)
        if button == .action { world.menuKey(.enter, down: isDown) }
    }

    private static func press(_ world: inout World, _ buttons: MenuButton...) {
        for button in buttons {
            hold(&world, button, true)
            run(&world, 4)
            hold(&world, button, false)
            run(&world)
        }
    }

    @Test func inventoryStopsTheWorld() throws {
        var world = try Self.cafe()
        let place = world.player.position
        Self.press(&world, .inventory)
        #expect(world.isWorldHidden && world.inCutscene && world.radio.isEmpty && world.stopsWheel)

        // Harry walks with the same buttons that move through the menu.
        Self.run(&world, controls: [.backward])
        #expect(world.inventoryScreen?.selection == .exit)
        Self.run(&world, 120, controls: [.forward])
        #expect(world.inventoryScreen?.selection == .item)
        let stays = world.player.position == place
        #expect(stays)

        Self.press(&world, .inventory)
        Self.run(&world)
        #expect(!world.isMenuOpen && !world.inCutscene && world.blackOpacity == 0 && !world.stopsWheel)
        Self.run(&world, controls: [.forward])
        let walks = world.player.position != place
        #expect(walks)
    }

    @Test func inventoryChangesWhatHarryHas() throws {
        var world = try Self.cafe()
        world.belongings.take(.radio)
        world.belongings.take(.flashlight)
        Self.press(&world, .inventory)
        let count = try #require(world.inventoryScreen).inventory.slotCount
        for _ in 0..<count where world.inventoryScreen.flatMap({ $0.item(at: $0.selected) }) != .radio {
            Self.press(&world, .right)
        }
        Self.press(&world, .action, .down, .action, .inventory)
        #expect(!world.belongings.isRadioOn && world.belongings.hasRadio)
    }

    @Test func mapNeedsPaperAndLight() throws {
        var world = try Self.cafe()
        world.belongings.replace(with: [:])
        world.belongings = Belongings()
        Self.press(&world, .map)
        // "No map" stands over the world.
        #expect(world.isMenuOpen && !world.isWorldHidden && world.subtitle != nil)
        Self.press(&world, .action, .action)
        #expect(!world.isMenuOpen)

        world.belongings.takePaperMap(world.belongings.paperMap)
        Self.press(&world, .map)
        #expect(world.mapScreen?.harry != nil && world.isWorldHidden)
        Self.press(&world, .map)
        #expect(!world.isMenuOpen)

        // From the inventory, and back into it.
        Self.press(&world, .inventory, .down, .right, .action)
        #expect(world.mapScreen?.isFromInventory == true)
        Self.press(&world, .cancel)
        Self.run(&world, 200)
        #expect(world.inventoryScreen?.selection == .map)
    }

    @Test func savedGameGoesOnElsewhere() throws {
        var world = try Self.cafe()
        world.startSaving(at: 1)
        Self.run(&world, 2)
        #expect(world.subtitle != nil)
        Self.press(&world, .action, .action)
        Self.run(&world)
        #expect(world.saveScreen != nil && world.events.flags.contains(186))

        Self.hold(&world, .action, true)
        var card: SaveCard?
        for _ in 0..<240 {
            world.advance(seconds: 1 / 120, controls: [], running: false)
            card = card ?? world.savedCard
        }
        Self.hold(&world, .action, false)
        let kept = try #require(card)
        #expect(kept.entries.count == 1 && kept == world.saveCard)
        Self.press(&world, .cancel)
        #expect(!world.isMenuOpen && !world.inCutscene)

        // Another world takes the card.
        var next = World(map: try TestDisc.map(.cafe), combatAssets: try TestDisc.combatAssets(), isPractice: false)
        next.finishForExploration()
        Self.run(&next, 60)
        next.saveCard = kept
        next.openSavedGames()
        Self.run(&next)
        Self.press(&next, .action)
        Self.run(&next, 240)
        let loaded = try #require(next.loadedGame)
        #expect(loaded == kept.entries.first?.record && next.blackOpacity == 1 && loaded.location == .cafe)

        // It starts where the notebook is, with all that has happened.
        let resumed = World(
            map: try TestDisc.map(.cafe), combatAssets: try TestDisc.combatAssets(),
            isPractice: false, arrival: loaded.story)
        let distance = simd_distance(resumed.player.groundPosition, world.player.groundPosition)
        #expect(distance < 0.01 && resumed.events.flags.isSuperset(of: loaded.story.flags))
        #expect(resumed.belongings.counts == world.belongings.counts)
    }

    /// `g_ItemTriggerItemIds`: every row that waits for a thing starts when Harry uses it.
    @Test(arguments: MapVisitTests.maps) func thingsOpenTheirRows(_ location: Location) throws {
        let map = try TestDisc.map(location), story = try #require(map.story)
        for event in story.playableRows where event.activation == .item {
            let item = StoryItem(rawValue: try #require(event.requiredItem))
            var row = MapEvent(
                row: event.row, requiredFlag: Self.spareFlag, completeFlag: event.completeFlag,
                transitionFlags: event.transitionFlags, target: event.target, trigger: .tick, activation: .item,
                sound: event.sound, song: event.song)
            row.requiredItem = item.rawValue

            var world = World(map: map, combatAssets: try TestDisc.combatAssets(), isPractice: false)
            world.play([], flags: [])
            Self.run(&world, 120)
            world.play([row], flags: [Self.spareFlag])
            world.belongings.take(item)
            Self.press(&world, .inventory)
            let screen = world.inventoryScreen
            let count = try #require(screen).inventory.slotCount
            for _ in 0..<count where world.inventoryScreen.flatMap({ $0.item(at: $0.selected) }) != item {
                Self.press(&world, .right)
            }
            Self.press(&world, .action)

            Self.hold(&world, .action, true)
            var hasStarted = false
            for _ in 0..<240 where !hasStarted {
                world.advance(seconds: 1 / 120, controls: [], running: false)
                hasStarted = world.activeEvent?.row == event.row
            }
            #expect(hasStarted, "\(location.title) row \(event.row) \(item)")
        }
    }

    /// func_80067914
    @Test func harryOnThePaperMap() throws {
        let tables = try #require(try TestDisc.map(.cafe).menus).paperMaps
        func place(_ map: PaperMap, in code: String, at x: Int, _ z: Int, heading: Int = 0) throws -> PaperMapPlace? {
            let name = try #require(Location(code: code)).name
            return PaperMapPlace(
                on: map.rawValue, current: map.rawValue, in: name, at: [x * 4096, z * 4096], heading: heading,
                tables: tables)
        }

        // The café is a door of the street.
        #expect(try place(.oldTown, in: "0_01", at: 0, 0)?.point == [33, -28])
        #expect(try place(.oldTown, in: "2_00", at: 100, -200)?.point == [69, 101])
        #expect(try place(.oldTown, in: "2_01", at: 0, 0, heading: 3000)?.yaw == (3000 + 2048) & 4095)
        #expect(try place(.oldTown, in: "1_00", at: 0, 0) == nil)
        #expect(
            PaperMapPlace(on: 1, current: 2, in: Location.cafe.name, at: .zero, heading: 0, tables: tables) == nil)
    }

    @Test func paperMapComesCloser() throws {
        let tables = try #require(try TestDisc.map(.cafe).menus).paperMaps
        let page = PaperMap.schoolGround.rawValue, upper = PaperMap.schoolUpper.rawValue
        var screen = PaperMapScreen(
            page: page, harry: nil, owned: [page, upper], tables: tables, isFromInventory: false)
        var pad = MenuPad()
        func tick(_ buttons: Set<MenuButton> = [], _ count: Int = 1, on black: BlackScreen = .clear) {
            for _ in 0..<count {
                pad.update(buttons)
                screen.tick(pad, screen: black)
            }
        }

        tick([], 3)
        #expect(screen.above == upper && screen.below == nil && screen.view.scale == 4096)
        tick([.enter])
        tick([], 40)
        #expect(screen.view == .init(scroll: [80, 60], scale: 2048) && screen.above == nil)
        tick([.right], 60)
        #expect(screen.view.scroll == [160, 60])
        tick([.enter])
        tick([], 40)
        #expect(screen.view == .init(scroll: .zero, scale: 4096))

        tick([.up])
        tick([], 1, on: .black)
        #expect(screen.page == upper)
        tick([], 3)
        #expect(screen.below == page)
    }
}
