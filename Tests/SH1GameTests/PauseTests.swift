import SH1Assets
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Game

/// SysState_GamePaused_Update and what it does to the sound.
struct PauseTests {
    private static let hz = 120

    private static func run(_ world: inout World, _ ticks: Int = 1, controls: Set<Control> = []) {
        for _ in 0..<ticks { world.advance(seconds: 1 / Double(hz), controls: controls, running: false) }
    }

    private static func press(_ world: inout World, _ button: MenuButton) {
        world.menuKey(button, down: true)
        run(&world)
        world.menuKey(button, down: false)
    }

    private static func cafe() throws -> World {
        var world = World(map: try TestDisc.map(.cafe), combatAssets: try TestDisc.combatAssets(), isPractice: false)
        world.finishForExploration()
        run(&world, 2 * hz)
        return world
    }

    @Test(.needsDisc) func pauseHoldsTheWorldAndCountsTheTime() throws {
        var world = try Self.cafe()
        Self.run(&world, 30, controls: [.forward])
        Self.press(&world, .pause)
        #expect(world.isPaused && !world.isWorldHidden && world.blackOpacity == 0)

        let place = world.player.position, time = world.playTime, scene = world.sceneTime
        Self.run(&world, 2 * Self.hz, controls: [.forward])
        let stays = world.player.position == place && world.sceneTime == scene
        #expect(stays && abs(world.playTime - time - 2) < 0.02)

        // Nothing but the same button leads on, and no menu opens behind it.
        for button in MenuButton.allCases where button != .pause { Self.press(&world, button) }
        #expect(world.isPaused)
        Self.press(&world, .pause)
        Self.run(&world, 30, controls: [.forward])
        #expect(!world.isMenuOpen && !world.inCutscene)
        let goesOn = world.player.position != place
        #expect(goesOn)
    }

    /// The display draws between two steps of the world, which both stay in the past during a pause.
    @Test(.needsDisc) func pauseHoldsThePicture() throws {
        var world = try Self.cafe()
        Self.run(&world, 60, controls: [.forward])
        Self.press(&world, .pause)
        Self.run(&world)
        #expect(world.isPaused)

        let still = world.presentation
        for _ in 0..<20 {
            world.advance(seconds: 1 / 190, controls: [.forward], running: true)
            let now = world.presentation
            #expect(now.camera.position == still.camera.position && now.camera.yaw == still.camera.yaw)
            #expect(now.player?.position == still.player?.position)
        }
    }

    @Test(.needsDisc) func pauseWaitsForTheEndOfAScene() throws {
        var world = World(map: try TestDisc.map(.cafe), combatAssets: try TestDisc.combatAssets(), isPractice: false)
        Self.run(&world, 10)
        #expect(world.inCutscene)
        Self.press(&world, .pause)
        #expect(!world.isPaused)
    }

    /// Combat Test has no menus, but a pause.
    @Test(.needsDisc) func practiceCanPause() throws {
        var world = World(
            map: try TestDisc.map(.opening), combatAssets: try TestDisc.combatAssets(), rules: CombatRules())
        Self.run(&world, 30)
        Self.press(&world, .pause)
        #expect(world.isPaused)
        Self.press(&world, .pause)
        #expect(!world.isPaused)
    }

    /// Bit 11 of the Q12 clock.
    @Test func wordBlinksTwiceASecond() {
        var screen = PauseScreen(), shows = [Bool]()
        for _ in 0..<8 {
            shows.append(screen.showsText)
            _ = screen.tick(raw: 1024, presses: [])
        }
        #expect(shows == [true, true, false, false, true, true, false, false])
        let isOver = screen.tick(raw: 34, presses: [.pause])
        #expect(isOver)
    }

    /// 127, 119 … 7, 0 and 4, 8 … 124, 127 at 25 pictures a second.
    @Test func soundFadesOutAndIn() {
        var volume = MasterVolume(), levels = [Int]()
        func fade(_ isMuted: Bool, pictures: Int) {
            levels = (0..<pictures).map { _ in
                volume.advance(raw: 164, isMuted: isMuted)
                return volume.level
            }
        }
        fade(true, pictures: 17)
        #expect(levels.prefix(2) == [119, 111] && levels.suffix(3) == [7, 0, 0])
        fade(false, pictures: 33)
        #expect(levels.prefix(2) == [4, 8] && levels.suffix(3) == [124, 127, 127])
    }

    @Test(.needsDisc) func chipFollowsTheMasterVolume() throws {
        let music = try #require(try TestDisc.map(.cafe).songs.first)
        var loud = SoundChip(music)
        let mix = MusicMix(layers: Array(repeating: 127, count: 9), sequence: 127)
        loud.perform(.song(mix))
        var quiet = loud, silent = loud
        quiet.perform(.master(60))
        silent.perform(.master(0))
        var hasSounded = false
        for _ in 0..<(SoundChip.sampleRate * 2) {
            let sample = loud.next(), low = quiet.next(), none = silent.next()
            guard low.left == sample.left * 60 / 127, low.right == sample.right * 60 / 127, none == (0, 0) else {
                Issue.record("\(sample) became \(low) and \(none).")
                return
            }
            hasSounded = hasSounded || sample.left != 0
        }
        #expect(hasSounded)
    }
}
