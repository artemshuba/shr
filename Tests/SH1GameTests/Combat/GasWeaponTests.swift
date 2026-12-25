import Foundation
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// ae9ba34 EUR player_control.c 1329–1340, 3596–3623, 3778–3850,
// 4731–4746, 8359–8371 and weapon_anim_data.c 50–77. Isolated
// player controllers followed by Anim_BlendLinear / PlayOnce /
// PlayLoop, no target. vCount 625 gives delta 162. Sound commands
// are recorded before advancing the upper key. Keep the 60 s clock
// running through release. The second raise must not replenish it.
@Test func combatGasPower() {
    for w in [Weapon.chainsaw, .drill] {
        let saw = w == .chainsaw
        let start = saw ? 12 : 16, ready = saw ? 29 : 25
        let idle = saw ? 41 : 43, warm = saw ? 59 : 58
        var f = RangeFixture(distance: 25)
        f.tap(.select(w))
        f.scene.key(.aim, down: true)
        for t in 1...61 {
            if t == 31 { f.scene.key(.aim, down: false) }
            if t == 45 { f.scene.key(.aim, down: true) }
            f.scene.tick(
                CombatStep(vCount: 625), player: &f.player, controls: [], running: false, collision: f.collision)
            let power = f.scene.gas
            #expect(power.remaining == (t < start ? 0 : 245760 - (t - start) * 162))
            #expect(power.cutting == (t >= start))
            #expect(f.scene.status.rounds == nil && f.scene.status.reserve == nil)
            if t == start - 1 { #expect(f.scene.upper.frame == (saw ? 573 : 577)) }
            if t == start { #expect(f.scene.noise == 64 && power.engine == 1179648) }
            if t == start + 1 { #expect(f.scene.noise == 32 && power.drill == (saw ? 0 : 1179648)) }
            if t == ready - 1 || t == warm - 1 { #expect(f.scene.phase == .raising) }
            if t == ready { #expect(f.scene.phase == .aiming && f.scene.upper.frame == 583) }
            if t == ready + 1 || t == warm + 1 {
                #expect(f.scene.track?.status == 69 && f.scene.upper.frame == (saw ? 650 : 637))
            }
            if t == 31 { #expect(f.scene.phase == .lowering) }
            if t == 32 { #expect(f.scene.track?.status == 65 && f.scene.upper.frame == (saw ? 649 : 636)) }
            if t == idle - 1 { #expect(f.scene.phase == .lowering && f.scene.upper.frame == (saw ? 638 : 626)) }
            if t == idle || t == 44 { #expect(f.scene.phase == .lowered) }
            if t == 46 { #expect(f.scene.track?.status == 67 && f.scene.upper.frame == (saw ? 638 : 626)) }
            if t == warm { #expect(f.scene.phase == .aiming && f.scene.upper.frame == (saw ? 649 : 636)) }
        }
        f.tap(.select(.handgun))
        f.advance(1)
        #expect(f.scene.weapon == .handgun && !f.scene.gas.powered && f.scene.gas.engine == 0)
    }
}

// ae9ba34 EUR Player_CombatAnimUpdate 2759–2880, 2987–3062,
// 3110–3157 and 3201–3242. Attack pulse at 36, plus 51 for the
// follow-up. Hold starts at 36. Drill direction sampled from the
// incoming controller before masking movement, 8686–8711. Lower and
// upper outputs are [poll, L status/key/fraction, U status/key/fraction,
// attack ID]. No level geometry, no target or damage callbacks.
@Test func combatGasActions() {
    func replay(
        _ weapon: Weapon, _ rows: [[Int]], direction: Set<Control> = [],
        hold: Bool = false, combo: Bool = false, line: SourceLocation = #_sourceLocation
    ) {
        var f = RangeFixture(distance: 25)
        f.tap(.select(weapon))
        f.scene.key(.aim, down: true)
        for t in 1...(rows.last?[0] ?? 1) {
            if t == (hold ? 33 : 35) || (combo && t == 50) { f.scene.key(.attack, down: true) }
            if t == (hold ? 44 : 36) || (combo && t == 51) { f.scene.key(.attack, down: false) }
            let input: Set<Control> = (34..<42).contains(t) ? direction : []
            f.scene.tick(
                CombatStep(vCount: 625), player: &f.player, controls: input, running: false, collision: f.collision)
            if weapon == .drill { #expect(f.player.motor?.speed == 0 && f.scene.gasAttack?.rawValue == 2) }
            guard let row = rows.first(where: { $0[0] == t }), let lower = f.player.motor?.legs else { continue }
            let upper = f.scene.upper
            let inputs = [
                t, lower.status, lower.key, lower.time & 4095, f.scene.track?.status ?? -1,
                upper.frame, Int(upper.fraction * 4096), f.scene.gasAttack?.rawValue ?? -1,
            ]
            #expect(inputs == row, "\(weapon) \(direction) at \(t)", sourceLocation: line)
        }
    }

    replay(
        .chainsaw,
        [
            [35, 57, 583, 0, 69, 653, 3912, 5],
            [36, 57, 583, 0, 69, 654, 3056, 5],
            [37, 63, 619, 0, 63, 619, 0, 5],
            [38, 63, 619, 2268, 63, 619, 2268, 5],
            [69, 63, 636, 2944, 63, 636, 2944, 5],
            [70, 63, 637, 0, 63, 637, 0, 5],
            [71, 63, 637, 0, 57, 583, 0, 5],
            [72, 63, 637, 0, 69, 650, 0, 5],
            [73, 63, 637, 0, 69, 650, 3240, 5],
        ])
    replay(
        .chainsaw,
        [
            [35, 57, 583, 0, 69, 653, 3912, 5],
            [36, 57, 583, 0, 69, 654, 3056, 5],
            [37, 59, 584, 0, 59, 584, 0, 15],
            [38, 59, 584, 2592, 59, 584, 2592, 15],
            [65, 59, 601, 2944, 59, 601, 2944, 15],
            [66, 59, 602, 0, 59, 602, 0, 15],
            [67, 59, 602, 0, 57, 583, 0, 5],
            [68, 59, 602, 0, 69, 650, 0, 5],
            [69, 59, 602, 0, 69, 650, 3240, 5],
        ], hold: true)
    replay(
        .chainsaw,
        [
            [50, 63, 626, 812, 63, 626, 812, 5],
            [51, 63, 626, 3080, 63, 626, 3080, 5],
            [57, 63, 630, 304, 63, 630, 304, 5],
            [58, 63, 630, 2572, 61, 603, 0, 25],
            [59, 61, 603, 2268, 61, 603, 2268, 25],
            [60, 61, 604, 440, 61, 604, 440, 25],
            [86, 61, 618, 0, 61, 618, 0, 25],
            [87, 61, 618, 0, 57, 583, 0, 5],
            [88, 61, 618, 0, 69, 650, 0, 5],
        ], combo: true)
    replay(
        .drill,
        [
            [35, 57, 583, 0, 69, 637, 2224, 2],
            [36, 57, 583, 0, 69, 638, 2016, 2],
            [37, 59, 584, 0, 59, 584, 0, 2],
            [38, 59, 584, 3888, 59, 584, 3888, 2],
            [50, 59, 596, 1392, 59, 596, 1392, 2],
            [51, 59, 597, 0, 59, 597, 0, 2],
            [52, 59, 597, 0, 57, 583, 0, 2],
            [53, 59, 597, 0, 69, 637, 0, 2],
            [54, 59, 597, 0, 69, 637, 3888, 2],
        ])
    replay(
        .drill,
        [
            [35, 57, 583, 0, 69, 637, 2224, 2],
            [36, 57, 583, 0, 69, 638, 2016, 2],
            [37, 61, 598, 0, 61, 598, 0, 2],
            [41, 61, 601, 672, 61, 601, 672, 2],
            [42, 61, 601, 3912, 61, 601, 3912, 2],
            [54, 61, 611, 0, 61, 611, 0, 2],
            [55, 61, 611, 0, 57, 583, 0, 2],
            [56, 61, 611, 0, 69, 637, 0, 2],
        ], direction: [.forward])
    replay(
        .drill,
        [
            [35, 57, 583, 0, 69, 637, 2224, 2],
            [36, 57, 583, 0, 69, 638, 2016, 2],
            [37, 63, 612, 0, 63, 612, 0, 2],
            [41, 63, 615, 1968, 63, 615, 1968, 2],
            [42, 63, 616, 1436, 63, 616, 1436, 2],
            [52, 63, 625, 0, 63, 625, 0, 2],
            [53, 63, 625, 0, 57, 583, 0, 2],
            [54, 63, 625, 0, 69, 637, 0, 2],
        ], direction: [.backward])
}

// ae9ba34 EUR combat.c 209–279, 300–420, 640–789, 862–967,
// 1240–1262, 1291–1292, 1323–1425 and 1531–1904. Isolated
// Combat_AttackUpdate. Level 288 in Q12, 1 m high hand, yaw 0,
// pitch 1024. Two alerted overlapping cylinders at mid-reach. The
// geometry stub is clear and the blood callback only counts events.
// Initialize the RNG to 1514 for each independent update.
@Test func combatGasSlash() throws {
    let arena = RangeFixture(distance: 25).collision
    let saw = MeleeWeapon.chainsaw
    let light = saw.light.attack
    func contacts(
        _ attack: MeleeSweep.Attack, _ t: Int, after: Int? = nil, left: Int = 0, right: Int = 0,
        powered: Bool = true, count: Int = 1, obstacle: TownCollision? = nil
    ) throws -> [Int] {
        let middle = (attack.range.lowerBound + attack.range.upperBound) / 2
        let body = BodyVolume(center: [0, 1, -Float(middle) / 4096], bottom: 0.875, top: 1.125, radius: 0.125)
        let trace = CombatTrace(bodies: Array(repeating: body, count: count), collision: obstacle ?? arena)
        var loop = WeaponSlash()
        func tick(_ x: Int, _ time: Int) -> WeaponSlash.Result? {
            let hand: SIMD3<Float> = [Float(x) / 4096, 1, 0]
            if loop.isOver { loop.request() }
            return loop.advance(
                attack, powered: powered, time: time, player: .zero, hand: hand,
                tip: hand + [0, 0, -1], trace: trace)
        }
        if let after { _ = tick(left, after) }
        let result = try #require(tick(right, t))
        var random = CombatRandom(seed: 1514)
        var blood = 0
        var totals = [0, 0]
        var push = SIMD3<Float>.zero
        var samples = [Int]()
        for step in result.hits {
            samples.append(step.sample)
            #expect(step.contacts.map(\.index) == Array(0..<count))
            for contact in step.contacts {
                let amount = result.roll(aware: true, random: &random)
                if amount != 0 || result.shock != 0 { blood += 1 }
                totals[contact.index] += amount
                if contact.index == 0 { push += step.impulse }
            }
        }
        #expect(samples == (obstacle != nil ? [] : left == 0 ? [1, 2, 3, 4] : [2, 3, 4]))
        return [
            result.scale, loop.finished ? -1 : 3, loop.checked, blood, totals[0], Int(push.x * 4096),
            Int(-push.z * 4096), totals[1], Int(random.seed),
        ]
    }
    #expect(try contacts(.drill, 4096, count: 2) == [78, 3, 4096, 8, 62466, 0, 312, 57329, 2987664082])
    #expect(try contacts(light, 4096, count: 2) == [56, 3, 4096, 8, 44847, 0, 56, 41159, 2987664082])
    #expect(try contacts(saw.heavy.attack, 4096, count: 2) == [68, 3, 4096, 8, 54457, 0, 68, 49979, 2987664082])
    #expect(try contacts(saw.follow.attack, 4096, count: 2) == [56, 3, 4096, 8, 44847, 0, 56, 41159, 2987664082])
    // Engine off: the original whole-key comparison reads a Q12
    // value. It still applies scaled shock and consumes all four rolls.
    #expect(try contacts(light, 28672, after: 24576, powered: false) == [204, 3, 28672, 4, 0, 0, 204, 0, 3052196542])
    #expect(try contacts(light, 28672, after: 24576) == [56, 3, 28672, 4, 43065, 0, 56, 0, 3052196542])
    #expect(try contacts(light, 69632, after: 65536) == [56, 3, 69632, 4, 43065, 0, 56, 0, 3052196542])
    for end in [73728, 77824] {
        #expect(try contacts(light, end, after: 65536) == [113, -1, 65536, 4, 86899, 0, 112, 0, 3052196542])
    }
    #expect(
        try contacts(light, 2268, after: 0, left: -3072, right: 1024) == [31, 3, 2268, 3, 18210, 11, 15, 0, 2009435163])
    #expect(try contacts(light, 1620, after: 16384) == [0, 3, 1620, 0, 0, 0, 0, 0, 3052196542])
    #expect(try contacts(.drill, 61440) == [1024, -1, 0, 4, 787500, 0, 4096, 0, 3052196542])
    #expect(try contacts(light, 61440) == [853, 3, 61440, 4, 655991, 0, 852, 0, 3052196542])
    let wall = try combatStreet(walls: [StreetBarrier(start: [-2, -0.25], end: [2, -0.25], radius: 0, height: 2)])
    #expect(try contacts(light, 4096, obstacle: wall) == [56, 3, 4096, 0, 0, 0, 0, 0, 1514])
}

// ae9ba34 EUR gas commands in items/utils.c 262–384, combat.c
// 969–1110. Direct calls with Q12 162. Attribute writes and stops
// replace the SPU. UpdateAttribs keeps an inaudible contact alive for
// another 12 updates while the Q12 level drops from unity to zero.
@Test func combatGasLevels() {
    var gas = GasWeapon()
    gas.start(.drill)
    #expect(gas.remaining == 245760 && gas.engine == 1179648 && gas.drill == 0)
    gas.advance(0, weapon: .drill, attackID: 2)
    #expect(gas.remaining == 245760 && gas.drill == 0)
    gas.advance(162, weapon: .drill, attackID: 2)
    var interrupted = gas
    interrupted.interrupt()
    #expect(interrupted.remaining == 0 && interrupted.engine == 0 && interrupted.drill == 1179648)
    interrupted.advance(162, weapon: .drill, attackID: 2)
    #expect(interrupted.drill == 1171456 && interrupted.pitch == -2)
    gas.finishStart()
    gas.interrupt()
    #expect(gas.engine == 1179648 && gas.drill == 1179648 && gas.remaining == 245598)
    gas.touch()
    #expect(GasWeapon.gain(gas.contact) == 128 && gas.contact == 1572864)
    for t in 1...19 {
        gas.advance(162, weapon: .drill, attackID: 2)
        if t == 1 { #expect(gas.contact == 1489920) }
        if t == 6 { #expect(gas.contact == 1075200 && GasWeapon.gain(gas.contact) == 6) }
        if t == 7 { #expect(gas.contact == 992256 && GasWeapon.gain(gas.contact) == 0) }
        if t == 18 { #expect(gas.contact == 79872) }
        if t == 19 { #expect(gas.contact == 0) }
    }
    for _ in 21...1517 { gas.advance(162, weapon: .drill, attackID: 2) }
    #expect(gas.remaining == 6 && gas.cutting)
    for t in 1...16 {
        gas.advance(162, weapon: .drill, attackID: 2)
        #expect(!gas.powered && !gas.cutting)
        if t == 1 { #expect(gas.drill == 1171456 && gas.pitch == -2) }
        if t == 15 { #expect(gas.drill == 1056768 && gas.pitch == -30) }
        if t == 16 { #expect(gas.drill == 0 && gas.pitch == 0) }
    }
    gas.start(.chainsaw)
    gas.interrupt()
    gas.touch()
    for id in [15, 25] { gas.advance(162, weapon: .chainsaw, attackID: id) }
    #expect(gas.remaining == 245436 && gas.cutting && gas.contact == 1572864)
    gas.advance(162, weapon: .chainsaw, attackID: 5)
    #expect(gas.contact == 1489920 && gas.drill == 0)
}

/// A kick or stomp with the motor running, and the levels that the C has on chosen updates.
struct MotorFinisher {
    let weapon: Weapon
    let action: FinishingMove.Action
    let hz: Int
    /// Q12 seconds of power left when the move starts.
    let power: Int
    /// The motor has just cut something.
    var contact = false
    /// An attack on Harry arrives on this update.
    var hurt: Int?
    /// The update, then the power left and the engine, drill and contact levels after it.
    let rows: [[Int]]
}

// ae9ba34 EUR player_control.c 1329–1340, func_80070DF0 565–645, Player_ReceiveDamage 7147–7155
// and Game_GasWeaponSfxUpdate in utils.c. Isolated with an exact 25 or 120 Hz schedule in Q12.
// Tick 0 is the first update of the move. From the first check until the release the weapon
// has attack 8 or 9, so only the power clock runs: a motor out of power keeps humming, a wind-down
// pauses and the contact level stands still. An attack on Harry gives the weapon its own attack back
// before the levels of the same update.
@Test(arguments: [
    MotorFinisher(
        weapon: .drill, action: .kick, hz: 25, power: 4096,
        rows: [
            [0, 3933, 1179648, 1179648, 0], [23, 164, 1179648, 1179648, 0], [24, 0, 1179648, 1179648, 0],
            [40, 0, 1179648, 1179648, 0], [41, 0, 0, 1171456, 0], [55, 0, 0, 1056768, 0], [56, 0, 0, 0, 0],
        ]),
    MotorFinisher(
        weapon: .chainsaw, action: .kick, hz: 25, power: 4096,
        rows: [
            [0, 3933, 1179648, 0, 0], [23, 164, 1179648, 0, 0], [24, 0, 1179648, 0, 0],
            [40, 0, 1179648, 0, 0], [41, 0, 0, 0, 0],
        ]),
    MotorFinisher(
        weapon: .drill, action: .stomp, hz: 25, power: 2048,
        rows: [
            [0, 1885, 1179648, 1179648, 0], [11, 82, 1179648, 1179648, 0], [12, 0, 0, 1171456, 0],
            [16, 0, 0, 1138688, 0], [17, 0, 0, 1130496, 0], [28, 0, 0, 1130496, 0], [29, 0, 0, 1122304, 0],
            [37, 0, 0, 1056768, 0], [38, 0, 0, 0, 0],
        ]),
    MotorFinisher(
        weapon: .chainsaw, action: .stomp, hz: 25, power: 245760, contact: true,
        rows: [
            [0, 245597, 1179648, 0, 1489408], [16, 242975, 1179648, 0, 146944], [17, 242811, 1179648, 0, 62976],
            [28, 241009, 1179648, 0, 62976], [29, 240845, 1179648, 0, 0],
        ]),
    MotorFinisher(
        weapon: .drill, action: .kick, hz: 25, power: 4096, hurt: 26,
        rows: [
            [24, 0, 1179648, 1179648, 0], [25, 0, 1179648, 1179648, 0], [26, 0, 0, 1171456, 0],
            [40, 0, 0, 1056768, 0], [41, 0, 0, 0, 0],
        ]),
    MotorFinisher(
        weapon: .drill, action: .kick, hz: 120, power: 4096,
        rows: [
            [0, 4062, 1179648, 1179648, 0], [119, 0, 1179648, 1179648, 0], [188, 0, 1179648, 1179648, 0],
            [189, 0, 0, 1175552, 0], [219, 0, 0, 1052672, 0], [220, 0, 0, 0, 0],
        ]),
    MotorFinisher(
        weapon: .drill, action: .stomp, hz: 120, power: 4096,
        rows: [
            [0, 4062, 1179648, 1179648, 0], [73, 1571, 1179648, 1179648, 0], [119, 0, 1179648, 1179648, 0],
            [128, 0, 1179648, 1179648, 0], [129, 0, 0, 1175552, 0], [159, 0, 0, 1052672, 0], [160, 0, 0, 0, 0],
        ]),
    MotorFinisher(
        weapon: .chainsaw, action: .stomp, hz: 120, power: 245760, contact: true,
        rows: [
            [0, 245726, 1179648, 0, 1555456], [73, 243235, 1179648, 0, 280064], [74, 243200, 1179648, 0, 262144],
            [128, 241357, 1179648, 0, 262144], [129, 241323, 1179648, 0, 244736],
        ]),
])
func combatGasFinisher(_ run: MotorFinisher) throws {
    // A shot leaves the Groaner on the ground, then Harry takes the motor in his hands.
    var f = RangeFixture(distance: 0.6, health: 165, second: [-5.5, -120])
    f.tap(.attack)
    f.advance(270)
    f.tap(.select(run.weapon))
    f.advance(1)
    f.scene.key(.attack, down: true)
    if run.action == .kick { f.scene.key(.attack, down: false) }
    for _ in 0..<120 where f.scene.finisher == nil { f.advance(1) }
    f.scene.key(.attack, down: false)
    #expect(f.scene.weapon == run.weapon && f.scene.finisher?.move.action == run.action)

    var gas = GasWeapon()
    gas.start(run.weapon)
    gas.finishStart()
    // During a kick only the clock runs.
    gas.advance(gas.remaining - run.power, weapon: run.weapon, attackID: MeleeSweep.Attack.kick.rawValue)
    if run.contact { gas.touch() }
    f.scene.arms.gas = gas

    let last = try #require(run.rows.last?.first)
    for tick in 0...last {
        let delta = (tick + 1) * 4096 / run.hz - tick * 4096 / run.hz
        if tick == run.hurt { f.scene.injury.contact(5003, from: 0) }
        f.scene.tick(
            CombatStep(delta: delta, control: delta), player: &f.player, controls: [], running: false,
            collision: f.collision)
        if tick == run.hurt { #expect(f.scene.finisher == nil && f.scene.injury.reacting) }
        guard let row = run.rows.first(where: { $0[0] == tick }) else { continue }

        let gas = f.scene.gas
        #expect([tick, gas.remaining, gas.engine, gas.drill, gas.contact] == row)
    }
}

// ae9ba34 EUR Player_LowerBodyUpdate 4909–4929 and 6385–6509.
// Forward on 34...58, tap on 36, no turning. The torso stays in the
// attack as Harry coasts to a walking key then returns to stance.
@Test func combatChainsawWalk() throws {
    let rows = [
        [33, 57, 583, 69, 652, 0, 0],
        [34, 57, 583, 69, 653, 0, 0],
        [35, 5, 1, 69, 653, 1951, 77],
        [36, 5, 1, 69, 654, 1951, 154],
        [37, 5, 2, 63, 619, 1951, 231],
        [42, 5, 7, 63, 621, 5734, 1289],
        [59, 5, 21, 63, 631, 5734, 5131],
        [60, 5, 22, 63, 631, 5734, 5357],
        [61, 63, 619, 63, 632, 3783, 5506],
        [62, 63, 619, 63, 632, 1832, 5578],
        [70, 63, 623, 63, 637, 0, 5578],
        [71, 63, 624, 57, 583, 0, 5578],
        [72, 63, 625, 69, 650, 0, 5578],
    ]
    var f = RangeFixture(distance: 25, street: try combatStreet())
    f.player.place(at: .zero, facing: 0, collision: f.collision)
    f.tap(.select(.chainsaw))
    f.scene.key(.aim, down: true)
    for t in 1...72 {
        if t == 35 { f.scene.key(.attack, down: true) }
        if t == 36 { f.scene.key(.attack, down: false) }
        f.scene.tick(
            CombatStep(vCount: 625), player: &f.player, controls: (34...58).contains(t) ? [.forward] : [],
            running: false, collision: f.collision)
        guard let row = rows.first(where: { $0[0] == t }), let motor = f.player.motor else { continue }
        let state = [
            t, motor.legs.status, motor.legs.key, f.scene.track?.status ?? -1, f.scene.upper.frame,
            motor.speed, Int(-f.player.position.z * 4096),
        ]
        #expect(state == row)
    }
}

// ae9ba34 EUR combat.c 969–1110 and sd_dat.c 836–839. Listener
// at the actor. Sfx_DistanceAttenuatedVolumeGet doubles the Q8
// gain at that point. Contact's VAB level is 77, the motors 127.
@Test func combatGasVoices() {
    var gas = GasWeapon()
    let camera = CameraPose(position: .zero, yaw: 0, pitch: 0)
    func voices(_ weapon: Weapon = .drill) -> [GasVoice] {
        gas.voices(weapon, player: .zero, camera: camera)
    }
    #expect(voices().isEmpty)
    gas.start(.drill)
    #expect(voices().map(\.channel.rawValue) == [1302])
    gas.advance(162, weapon: .drill, attackID: 2)
    let interrupted = gas
    gas.touch()
    #expect(voices().map(\.channel.rawValue) == [1302, 1303, 1300])
    #expect(voices().map(\.mix.left) == [32, 32, 77])
    for t in 1...19 {
        gas.advance(162, weapon: .drill, attackID: 2)
        #expect(voices().count == (t < 19 ? 3 : 2))
        if t == 1 { #expect(voices().last?.mix.right == 65) }
        if t >= 7 && t < 19 { #expect(voices().last?.mix.left == 0) }
    }
    gas = interrupted
    gas.interrupt()
    gas.advance(162, weapon: .drill, attackID: 2)
    #expect(voices().map(\.channel) == [.drill])
    #expect(voices().first?.pitchChange == -4)
    for _ in 2...16 { gas.advance(162, weapon: .drill, attackID: 2) }
    #expect(voices().isEmpty)
    gas.start(.chainsaw)
    gas.touch()
    #expect(voices(.chainsaw).map(\.channel.rawValue) == [1301, 1300])
    gas = GasWeapon()
    #expect(voices(.chainsaw).isEmpty)
}

// SLES-01514 integration. These Q8 positions are computed independently
// from HB_BASE and HB_WEP6/8 using the EUR hierarchy and offsets at
// player_control.c 7891–7934. The street replay compares scheduling only.
@Test(.needsDisc)
func combatStreetGas() throws {
    let assets = try TestDisc.combatAssets()
    let anchors: [(Weapon, Int, SIMD3<Float>, SIMD3<Float>)] = [
        (.chainsaw, 573, [16, -287, 68], [-148, -360, 236]),
        (.chainsaw, 599, [21, -242, -21], [-14, -196, 218]),
        (.drill, 577, [39, -281, -70], [30, -311, 104]),
        (.drill, 603, [11, -332, 31], [3, -472, 142]),
    ]
    for (weapon, key, hand, tip) in anchors {
        let arm = assets[weapon]
        let name = weapon == .drill ? "DRILL" : "CSAW"
        #expect(arm.model.name == name && arm.model.texturePath == "ITEM/\(name).TIM")
        let pose = PoseSample(frame: key)
        let actual = arm.anchors(
            hero: assets.hero, locomotion: pose, upper: pose,
            position: .zero, heading: 0, pitch: 0, yaw: 0)
        let native = SIMD3<Float>(256, -256, -256)
        #expect(actual.hand * native == hand && actual.tip * native == tip)
    }
    var world = try World(map: TestDisc.map(.opening, loadStory: false), combatAssets: assets)
    // Shared smoke draws alter the attack jump timing. With the
    // same input schedule the downward thrust passes under the first
    // Groaner. Keep both paths as integration regressions.
    let runs: [(Weapon, Set<Control>)] = [(.chainsaw, []), (.drill, []), (.drill, [.forward]), (.drill, [.backward])]
    for (weapon, direction) in runs {
        var prior: [[Int]]?
        for hz in [120, 30] {
            var frames: [[Int]] = []
            var channels: Set<GasVoice.Channel> = []
            var attacks: Set<Int> = []
            var hit = false
            var hasSmoke = false
            var hasBlood = false
            let health = try #require(world.combat).dogs.map(\.healthQ12)
            world.combatKey(.select(weapon), down: true)
            world.combatKey(.aim, down: true)
            for i in 0..<(hz * 5) {
                if i == hz * 3 / 2 { world.combatKey(.attack, down: true) }
                let buttons: Set<Control> = i >= hz * 3 / 2 ? direction : []
                world.advance(seconds: 1.0 / Double(hz), controls: buttons, running: false)
                guard let scene = world.combat else { break }
                if let attack = scene.gasAttack { attacks.insert(attack.rawValue) }
                channels.formUnion(scene.gasVoices.map(\.channel))
                hit = hit || scene.status.hit
                hasSmoke = hasSmoke || scene.effects.sprites.contains { $0.smoke }
                hasBlood = hasBlood || scene.effects.sprites.contains { !$0.smoke }
                #expect(scene.effects.flash == nil)
                if (i + 1).isMultiple(of: hz / 30) {
                    frames.append(
                        [
                            scene.upper.frame, scene.gas.remaining, scene.gas.contact, scene.hp,
                            scene.effects.starterCord == nil ? 0 : 1, scene.effects.activeCount,
                        ] + scene.dogs.map(\.healthQ12))
                }
            }
            #expect(world.combat?.status.weapon == weapon)
            #expect(world.combat?.status.rounds == nil && world.combat?.status.reserve == nil)
            #expect(attacks == (weapon == .drill ? [2] : [5, 15]))
            #expect(channels.contains(weapon == .drill ? .drill : .saw))
            #expect(channels.contains(.pull) == (weapon == .drill))
            #expect(hasSmoke)
            let remaining = try #require(world.combat).dogs.map(\.healthQ12)
            #expect(remaining.count == 2)
            if direction.contains(.backward) {
                #expect(health == remaining)
                #expect(!hit && !channels.contains(.contact))
                #expect((world.combat?.hp ?? 100) < 100)
            } else {
                #expect(hit && channels.contains(.contact) && hasBlood, "\(weapon) \(hz) \(direction)")
                #expect(zip(health, remaining).allSatisfy { $0 > $1 })
            }
            if let prior { #expect(prior == frames) }
            prior = frames
            // The arena waits for the current attack or hit reaction
            // to finish. Changing equipment must release all loops on
            // the first tick with the new weapon, with no trailing cue.
            world.combatKey(.attack, down: false)
            world.combatKey(.aim, down: false)
            for _ in 0..<(hz * 2) {
                if world.combat?.reacting == false { world.combatKey(.select(.handgun), down: true) }
                world.advance(seconds: 1.0 / Double(hz), controls: [], running: false)
                if world.combat?.weapon == .handgun { break }
            }
            #expect(world.combat?.weapon == .handgun && world.combat?.status.powerSeconds == nil)
            #expect(world.combat?.gasVoices.isEmpty == true)
            world.reset()
            #expect(world.combat?.weapon == .handgun && world.combat?.gasVoices.isEmpty == true)
        }
    }
}

// ae9ba34 EUR. The Q12 timer is set after the start tick. At 1517
// subsequent updates of 162 there are six units left. Isolated
// Player_CombatAnimUpdate with the last decrement applied before
// the controller holds both cold rows on key 568, fraction zero.
@Test func combatGasExpiry() throws {
    let floor = try combatStreet()
    for weapon in [Weapon.chainsaw, .drill] {
        let start = weapon == .chainsaw ? 12 : 16
        var scene = CombatScene(collision: floor, rig: RangeFixture.rig(), spawns: [])
        var player = TownPlayer(collision: floor)
        player.place(at: .zero, facing: 0, collision: floor)
        scene.key(.select(weapon), down: true)
        scene.key(.aim, down: true)
        for t in (1 - start)...1533 {
            scene.tick(CombatStep(vCount: 625), player: &player, controls: [], running: false, collision: floor)
            if t == 0 { #expect(scene.status.powerSeconds == 60) }
            if t == 1517 {
                #expect(scene.status.powerSeconds == 1 && scene.gas.remaining == 6)
                #expect(scene.track?.status == 69 && scene.gas.cutting)
            }
            if t >= 1518 {
                #expect(scene.gas.remaining == 0 && !scene.gas.cutting)
                #expect(scene.track?.status == 57 && scene.upper.frame == 568 && scene.upper.fraction == 0)
                #expect(scene.gasVoices.isEmpty == (weapon == .chainsaw || t == 1533))
            }
        }
        scene.key(.aim, down: false)
        scene.tick(CombatStep(vCount: 625), player: &player, controls: [], running: false, collision: floor)
        #expect(scene.phase == .lowering)
    }
}

// World copies are independent replays. In particular, a later
// equipment change must not mutate an earlier saved state.
@Test(.needsDisc)
func combatWorldSnapshots() throws {
    var world = try World(map: TestDisc.map(.opening, loadStory: false), combatAssets: TestDisc.combatAssets())
    let start = world
    world.combatKey(.select(.drill), down: true)
    world.combatKey(.aim, down: true)
    for _ in 1...30 { world.advance(seconds: 1.0 / 30, controls: [], running: false) }
    var branch = world
    let snapshot = try #require(world.combat)
    #expect(snapshot.gas.powered && !snapshot.gasVoices.isEmpty)
    #expect(start.combat?.weapon == .handgun && start.combat?.gasVoices.isEmpty == true)
    branch.setUnlimitedAmmunition(false)
    branch.stopCombatInput()
    branch.combatKey(.select(.handgun), down: true)
    for _ in 1...30 { branch.advance(seconds: 1.0 / 30, controls: [], running: false) }
    #expect(branch.combat?.weapon == .handgun && branch.combat?.gasVoices.isEmpty == true)
    #expect(world.combat?.status == snapshot.status && world.combat?.gasVoices == snapshot.gasVoices)
    #expect(world.combat?.ammunition.unlimited == true && branch.combat?.ammunition.unlimited == false)
    #expect(world.combat?.dogs.map(\.position) == snapshot.dogs.map(\.position))
    world.reset()
    #expect(start.combat?.status == world.combat?.status && branch.combat?.ammunition.unlimited == false)
}

// ae9ba34 EUR Player_CombatUpdate 7817–7826, 7996–8028. Isolated
// func_8006342C + 80063A50 from env_effects.c, pre-transformed saw
// exhaust [-15,-272,114] Q8, seed 1514, vCount 625, empty pool.
@Test func combatGasParticles() throws {
    for k in 571...584 {
        #expect(StarterCord.visible(attack: 5, lower: 0, upper: k) == ((572...583).contains(k)))
        #expect(!StarterCord.visible(attack: 15, lower: 0, upper: k))
        #expect(!StarterCord.visible(attack: 25, lower: 0, upper: k))
    }
    for lower in 576...578 {
        for upper in 582...584 {
            #expect(StarterCord.visible(attack: 2, lower: lower, upper: upper) == (lower >= 577 && upper == 582))
        }
    }
    // The local translation and the node origin are both shifted
    // independently, even when the whole screen point is an exact Q8.
    let line = StarterCord(right: [1, 1, -1], left: [-1, 0, 1], player: [1, -8, -16] / 4096)
    #expect(line.right * 256 == [255, 257, -256])
    #expect(line.left * 256 == [-257, 1, 256])
    var f = BloodFixture()
    for (power, speed, poll, expected) in [
        (true, 0, 162, true), (true, 0, 0, false), (false, 0, 162, false),
        (true, 12999, 162, false), (true, 0, 162, true), (true, 13000, 162, true),
        (true, 0, 162, true), (true, 0, 162, false),
    ] {
        let emits = f.effects.emitsExhaust(powered: power, speed: speed, control: poll)
        #expect(emits == expected)
    }
    f.effects.smoke(at: SIMD3<Float>(-15, 272, -114) / 256, weapon: .chainsaw, random: &f.random)
    #expect(f.random.seed == 2332985894 && f.effects.activeCount == 3)
    f.step()
    let particles = f.effects.sprites
    try #require(particles.count == 3)
    #expect(particles.map(\.position) == [[-286, -4398, 1922], [-115, -4231, 1830], [-133, -4345, 1793]])
    #expect(particles.map(\.pattern) == [2806, 2314, 1415])
    #expect(particles.map(\.elapsed) == [170, 177, 185])
    #expect(particles.map(\.size) == [0, 1, 2])
    #expect(particles.allSatisfy { $0.smoke && $0.intensity == 48 })
    #expect(f.effects.flash == nil && f.random.seed == 2977880839)
    f.step(14)
    #expect(f.effects.activeCount == 0)
    // The partially filled final group must neither claim a nonexistent
    // 201st slot nor draw random values for it.
    var pool = BloodFixture()
    pool.random = CombatRandom(seed: 1514, recording: true)
    for _ in 1...68 { pool.effects.smoke(at: .zero, weapon: .drill, random: &pool.random) }
    #expect(pool.effects.activeCount == 200 && pool.random.draws?.count == 800)
}

// Every contact bleeds in Combat_HitApply, and a higher rate makes more of
// them. The counts at 25 Hz are SHR's own on the original's schedule, the
// contacts themselves are compared with C in combatGasSlash. The original
// makes no blood on the update after a loop rewinds, hence the wider margin
// for the running tool.
@Test func combatGasBlood() throws {
    let runs: [(weapon: Weapon, hold: Bool, idle: Int, stroke: Int)] = [
        (.chainsaw, false, 172, 136), (.chainsaw, true, 172, 116), (.drill, false, 152, 60),
    ]
    for run in runs {
        let original = try GasBloodRun(run.weapon, hz: 25, hold: run.hold)
        #expect(original.idle.contacts == 200)
        #expect(original.idle.blood == run.idle && original.stroke.blood == run.stroke, "\(run)")

        for hz in [30, 120] {
            let smooth = try GasBloodRun(run.weapon, hz: hz, hold: run.hold)
            // Damage still rolls on all four samples of every update.
            #expect(smooth.idle.contacts == hz * 8)
            // The links around a short stroke cost it a few updates.
            #expect(smooth.stroke.contacts * 25 > original.stroke.contacts * hz * 4 / 5)
            let damage = Double(smooth.stroke.damageQ12) / Double(original.stroke.damageQ12)
            #expect((0.8...1.2).contains(damage), "\(run) \(hz) \(damage)")
            #expect((run.idle...200).contains(smooth.idle.blood), "\(run) \(hz) \(smooth.idle)")
            #expect(abs(smooth.stroke.blood - run.stroke) <= 8, "\(run) \(hz) \(smooth.stroke)")
        }
    }

    // One enemy's blood does not hold back another's.
    let single = try GasBloodRun(.chainsaw, hz: 120)
    let pair = try GasBloodRun(.chainsaw, hz: 120, blocks: [[0, 0, 1], [0.1, 0, 1]])
    #expect(pair.stroke.contacts == 2 * single.stroke.contacts)
    #expect(pair.stroke.blood == 2 * single.stroke.blood)
}

/// An enemy that takes every cut and stays where it is.
private struct ChoppingBlock: CombatEnemy {
    let position: SIMD3<Float>
    private(set) var takenQ12 = 0

    let blood = BloodSource.scratcher
    let facing = 0
    let healthQ12 = 4096
    let lowAimPriority = false
    let hasDetectedPlayer = true
    let leaping = false
    let cameraAnchor = CameraAnchor(lift: 0)
    let figure: EnemyFigure? = nil
    var body: BodyVolume { BodyVolume(center: position + [0, 0.8, 0], bottom: 0, top: 1.6, radius: 0.3) }
    var cylinder: ActorCylinder { .harry(position) }

    init(_ position: SIMD3<Float>) {
        self.position = position
    }

    mutating func take(_ damage: EnemyDamage) {
        takenQ12 += damage.amountQ12
    }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        nil
    }
}

/// Harry with a gas tool in front of still enemies.
private struct GasBloodRun {
    struct Count {
        var contacts = 0, blood = 0, damageQ12 = 0
    }

    /// Two seconds of the running tool in the enemies, before the attack.
    private(set) var idle = Count()
    /// One attack, from its first update to the return to the aim.
    private(set) var stroke = Count()

    init(
        _ weapon: Weapon, hz: Int, blocks: [SIMD3<Float>] = [[0, 0, 1]], hold: Bool = false
    ) throws {
        let street = try combatStreet()
        var player = TownPlayer(collision: street)
        player.place(at: .zero, facing: .pi, collision: street)
        var arms = WeaponController(rules: CombatRules())
        var field = CombatField(random: CombatRandom(recording: true))
        var enemies = CombatEnemyGroup(blocks.map { ChoppingBlock($0) })
        var clock = EventClock(hz: hz), polls = EventClock(hz: 25), phase = 0
        func press(_ key: CombatKey, _ down: Bool = true) {
            arms.input.set(key, down: down, phase: arms.phase, reacting: false, finishing: false)
        }

        press(.select(weapon))
        press(.aim)
        let attack = hz * 4, release = attack + (hold ? hz / 2 : hz / 25)
        for tick in 0..<(hz * 6) {
            if tick == attack { press(.attack) }
            if tick == release { press(.attack, false) }
            phase += 25
            let poll = phase >= hz
            if poll { phase -= hz }
            let step = CombatStep(delta: clock.tick(), control: poll ? polls.tick() : 0)

            // An empty pool, so that every call finds room for its particles.
            field.effects = CombatEffects()
            let drawn = field.random.draws?.count ?? 0, taken = Self.taken(enemies)
            if let cut = arms.gasAttack { arms.gas.advance(step.delta, weapon: weapon, attackID: cut.rawValue) }
            arms.input.trigger.sample(poll: poll, aimedGun: false)
            arms.update(step, player: &player, field: &field)
            _ = arms.attack(
                step, &player, controls: [], collision: street, raiseTrace: nil, rig: RangeFixture.rig(),
                enemies: &enemies, field: &field)

            let draws = (field.random.draws ?? []).dropFirst(drawn)
            // One damage roll per contact. A blood call makes one particle per
            // size unit, with seven draws each.
            let size = arms.gasAttack?.bloodSize ?? 1
            let count = Count(
                contacts: draws.count { $0.caller == .damage },
                blood: draws.count { $0.caller == .blood } / (7 * size), damageQ12: Self.taken(enemies) - taken)
            if (attack - hz * 2..<attack).contains(tick) { idle.add(count) }
            if tick >= attack && arms.phase.isSwing { stroke.add(count) }
        }
    }

    private static func taken(_ enemies: CombatEnemyGroup) -> Int {
        enemies.enemies.reduce(0) { $0 + (($1 as? ChoppingBlock)?.takenQ12 ?? 0) }
    }
}

extension GasBloodRun.Count {
    fileprivate mutating func add(_ other: Self) {
        contacts += other.contacts
        blood += other.blood
        damageQ12 += other.damageQ12
    }
}
