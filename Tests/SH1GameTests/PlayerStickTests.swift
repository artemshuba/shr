import SHCore
import SH1Assets
import Testing
@testable import SH1Game

// EUR ae9ba34, player_control.c. The reference values come from the C text of
// Player_Controller 8574–8580, func_80070B84, func_80070CF0, Player_CharaRotate
// and the walk, run and back cases of Player_VariableAnimDurationGet, compiled
// alone with stubbed state. Delta is 164. No animation or collision runs there.
private let step = CombatStep(vCount: 634)

private func stick(x: Int = 0, y: Int = 0) -> PlayerStick { PlayerStick(x: x, y: y) }

private func advance(
    _ player: inout TownPlayer, _ stick: PlayerStick, digital: Set<Control> = [], running: Bool = false,
    on street: TownCollision
) {
    player.updateCombat(
        step, controls: stick.steer(digital), stick: stick, running: running, stance: .init(),
        health: 409600, contacts: 0, actors: [], collision: street)
}

@Test func stickDeadZoneMatchesTheOriginal() {
    // Raw value, left and right strength on X, forward and backward on Y.
    let rows = [
        [-128, 64, 0, 1, 0], [-100, 36, 0, 1, 0], [-65, 1, 0, 1, 0], [-64, 0, 0, 0, 0], [0, 0, 0, 0, 0],
        [63, 0, 0, 0, 0], [64, 0, 1, 0, 1], [100, 0, 37, 0, 1], [127, 0, 64, 0, 1],
    ]
    for row in rows {
        let sideways = stick(x: row[0]), lengthwise = stick(y: row[0])
        let turns = sideways.steer([]), moves = lengthwise.steer([])
        #expect((turns.contains(.left) ? sideways.turnStrength : 0) == row[1])
        #expect((turns.contains(.right) ? sideways.turnStrength : 0) == row[2])
        #expect(moves.contains(.forward) == (row[3] == 1) && moves.contains(.backward) == (row[4] == 1))
        #expect(sideways.isEngaged == !turns.isEmpty)
    }
}

@Test func stickReplacesDigitalDirectionsOnlyWhenEngaged() {
    let digital: Set<Control> = [.backward, .left, .stepLeft, .farView]
    #expect(stick(x: 40, y: -64).steer(digital) == digital)
    #expect(stick(y: -90).steer(digital) == [.forward, .stepLeft, .farView])
}

@Test func tiltCoversTheRawRange() {
    #expect(PlayerStick(tilt: .zero) == .neutral)
    #expect(PlayerStick(tilt: [1, 1]) == stick(x: 127, y: -128))
    #expect(PlayerStick(tilt: [-1, -1]) == stick(x: -128, y: 127))
    #expect(PlayerStick(tilt: [2, -2]) == stick(x: 127, y: 127))
}

@Test func tiltSetsSpeedAndStride() {
    // Raw Y, walking speed, running speed with a foot down, then key rates for
    // walking, running with a foot down and the same once the stick is released.
    let forward = [
        [-65, 3113, 8320, 49808, 66560], [-66, 3155, 8448, 50480, 67584], [-80, 3737, 10240, 59792, 81920],
        [-96, 4403, 12288, 70448, 98304], [-112, 5068, 14336, 81088, 114688],
        [-127, 5692, 16256, 91072, 130048], [-128, 5734, 16384, 91744, 131072],
    ]
    for row in forward {
        var pace = StickPace(stick: stick(y: row[0]))
        pace.latch(forward: true)
        #expect(pace.speed(in: .walk) == row[1] && pace.runSpeed(.normal, key: 32) == row[2])
        #expect(pace.runSpeed(.normal, key: 38) == 16384)
        #expect(pace.keyRate(.walk, key: 10) == row[3] && pace.keyRate(.run, key: 32) == row[4])
        #expect(pace.keyRate(.run, key: 38) == 131072)

        pace.stick = .neutral
        #expect(pace.keyRate(.walk, key: 10) == row[3])
        #expect(pace.keyRate(.run, key: 32) == row[4] && pace.keyRate(.run, key: 38) == row[4])
    }

    let back = [[64, 3072, 62914], [80, 3481, 71290], [96, 3891, 79687], [112, 4300, 88063], [127, 4684, 95927]]
    for row in back {
        var pace = StickPace(stick: stick(y: row[0]))
        pace.latch(forward: false)
        #expect(pace.speed(in: .back) == row[1] && pace.keyRate(.back, key: 50) == row[2])
    }

    let digital = StickPace()
    #expect(digital.speed(in: .walk) == 5734 && digital.runSpeed(.normal, key: 32) == 16384)
    #expect(digital.keyRate(.walk, key: 10) == nil && digital.keyRate(.idle, key: 503) == nil)
}

@Test func tiltSetsTurningRate() throws {
    let street = try combatStreet()
    // Raw X and the yaw change per update, standing (7) and with run held (10).
    let rows = [
        (-128, -72, -103), (-100, -41, -58), (-65, -2, -2), (-64, 0, 0), (64, 1, 1), (100, 41, 59), (127, 71, 102),
    ]
    for (x, standing, hurried) in rows {
        for (running, expected) in [(false, standing), (true, hurried)] {
            var player = TownPlayer(collision: street)
            player.place(at: .zero, facing: 0, collision: street)
            advance(&player, stick(x: x), running: running, on: street)
            #expect(player.motor?.yaw == expected & 4095)
        }
    }
}

@Test func tiltOutlivesTheStickUntilADigitalPress() throws {
    let street = try combatStreet()
    var player = TownPlayer(collision: street)
    player.place(at: .zero, facing: 0, collision: street)
    for _ in 1...12 { advance(&player, stick(y: -80), on: street) }
    #expect(player.motor?.speed == 3737 && player.motor?.legs.keyRate == 59792)

    // The first digital update still uses the old tilt and then clears it.
    advance(&player, .neutral, digital: [.forward], on: street)
    #expect(player.motor?.speed == 3737)
    advance(&player, .neutral, digital: [.forward], on: street)
    #expect(player.motor?.speed == 5712)
    advance(&player, .neutral, digital: [.forward], on: street)
    #expect(player.motor?.speed == 5734 && player.motor?.legs.keyRate == 22 * 4096)
}

@Test func explorationFollowsTheStick() throws {
    let street = try combatStreet()

    func explore(_ stick: PlayerStick, digital: Set<Control> = [], running: Bool = false) -> TownPlayer {
        var player = TownPlayer(collision: street)
        player.place(at: .zero, facing: 0, collision: street)
        for _ in 1...60 {
            player.update(
                1 / 120, controls: stick.steer(digital), stick: stick, running: running, collision: street)
        }
        return player
    }

    #expect(explore(.neutral, digital: [.forward]).speed == 1.4)
    #expect(explore(stick(y: -128)).speed == 1.4)
    #expect(explore(stick(y: -80)).speed == GroanerMovement.metres(3737))
    #expect(explore(stick(y: 80)).speed == GroanerMovement.metres(3481))

    let gentle = explore(stick(x: 95)).yaw, full = explore(stick(x: 127)).yaw
    #expect(full == explore(.neutral, digital: [.right]).yaw)
    #expect(abs(gentle * 2 - full) < 1e-4)
}
