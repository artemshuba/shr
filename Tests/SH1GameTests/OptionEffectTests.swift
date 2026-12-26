import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// What the extra options change in the game.
struct OptionEffectTests {
    /// Player_CharaRotate and Player_LowerBodyUpdate 4870.
    @Test func walkingFollowsTheOptions() throws {
        let street = try combatStreet()
        func walk(_ change: (inout WalkingHabits) -> Void = { _ in }, running: Bool = false) -> TownPlayer {
            var player = TownPlayer(collision: street)
            player.place(at: .zero, facing: 0, collision: street)
            change(&player.habits)
            for _ in 0..<12 {
                player.updateCombat(
                    CombatStep(vCount: 634), controls: running ? [.backward] : [.backward, .left], running: running,
                    stance: .init(weapon: .pipe), health: 409_600, contacts: 0, actors: [], collision: street)
            }
            return player
        }

        let usual = walk(), reversed = walk { $0.reversesRetreat = true }
        #expect(usual.yaw * reversed.yaw < 0 && abs(usual.yaw + reversed.yaw) < 0.01)

        // The button itself makes him jump, although he runs without it.
        #expect(walk(running: true).motor?.state == .jumpBack)
        #expect(walk({ $0.reversesRun = true }, running: true).motor?.state == .back)
        #expect(walk { $0.reversesRun = true }.motor?.state == .jumpBack)
    }

    /// `extraWeaponCtrl`: `g_Player_IsAiming` holds a press for one update, and only a hanging or a ready weapon heeds it.
    @Test func switchedWeaponStaysReady() {
        var range = RangeFixture(distance: 20)
        var options = GameOptions()
        options.holdsToAim = false
        range.scene.follow(options)
        range.tap(.aim)
        range.advance(12)
        #expect(range.scene.arms.phase == .raising)

        // Too early, so nothing comes of it.
        range.tap(.aim)
        range.advance(240)
        #expect(range.scene.arms.phase == .aiming)
        range.tap(.aim)
        range.advance(12)
        #expect(range.scene.arms.phase == .lowering)

        // A held button is one press.
        range.advance(240)
        range.scene.key(.aim, down: true)
        range.advance(240)
        #expect(range.scene.arms.phase == .aiming)
        range.scene.key(.aim, down: false)
        range.advance(60)
        #expect(range.scene.arms.phase == .aiming)

        // Another weapon hangs down until the next press, and "Press" goes by the button again.
        range.tap(.select(.pipe))
        range.advance(240)
        #expect(range.scene.weapon == .pipe && range.scene.arms.phase == .lowered)
        range.scene.key(.aim, down: true)
        range.scene.follow(GameOptions())
        range.advance(240)
        #expect(range.scene.arms.phase == .aiming)
        range.scene.key(.aim, down: false)
        range.advance(240)
        #expect(range.scene.arms.phase == .lowered)
    }

    @Test func newBloodTakesTheColor() {
        var range = RangeFixture(distance: 2)
        var options = GameOptions()
        options.bloodColor = .green
        range.scene.follow(options)
        range.tap(.attack)
        var palettes = Set<Int>()
        for _ in 0..<240 {
            range.advance(1)
            palettes.formUnion(range.scene.effects.sprites.filter { !$0.smoke }.map(\.tile.palette))
        }
        #expect(palettes == [BloodSource.groaner.palette(in: .green)])
    }

    @Test(.needsDisc) func worldFollowsTheOptions() throws {
        var world = World(map: try TestDisc.map(.cafe), combatAssets: try TestDisc.combatAssets(), isPractice: false)
        world.finishForExploration()
        #expect(!world.looksAhead([]) && world.looksAhead([.farView]))
        world.options.reversesView = true
        world.options.reversesRetreat = true
        world.options.aimsForPlayer = true
        world.options.holdsToAim = false
        let looks = world.looksAhead([]), looksWithButton = world.looksAhead([.farView])
        let extra = world.encounter?.scene.arms.rules.extraAutoAiming
        let switches = world.encounter?.scene.arms.input.switchesAim, habits = world.player.habits
        #expect(looks && !looksWithButton && habits.reversesRetreat && !habits.reversesRun)
        #expect(extra == false && switches == true)
    }

    /// WorldEnv_Apply
    @Test func brightnessLiftsThePicture() {
        var options = GameOptions()
        #expect(options.screenLift == 28)
        options.brightness = 7
        #expect(options.screenLift == 60)
    }
}
