import Foundation
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// ae9ba34 EUR player_control.c 2750–3247, 6318–6467, weapon_anim_data.c
// rows 0–49. Flat floor, empty searches, Q12 dt 162, aim on updates 1–65.
// Controller supplies the tap or hold decision on updates 16 and 17.
// Sample the incoming key before attack audio and the advanced masks after.
private extension RangeFixture {
    mutating func meleePoll(
        _ tick: Int, _ weapon: Weapon, heavy: Bool = false,
        repeatAt: Int? = nil, controls: Set<Control> = []
    ) {
        if tick == 1 {
            tap(.select(weapon))
            scene.key(.aim, down: true)
        }
        if tick == 66 { scene.key(.aim, down: false) }
        if heavy {
            if tick == 13 { scene.key(.attack, down: true) }
            if tick == 17 { scene.key(.attack, down: false) }
        } else if tick == 15 || tick == repeatAt {
            tap(.attack)
        }
        scene.clearSounds()
        scene.tick(
            CombatStep(vCount: 625), player: &player, controls: controls,
            running: false, collision: collision)
    }
}

@Test func combatMeleeActions() {
    // weapon, ready poll and key, lower entry key and exit poll,
    // tap / hold (first key, last key, sound poll, return to aim).
    typealias Swing = (first: Int, last: Int, sound: Int, end: Int)
    let cases: [(Weapon, Int, Int, Int, Int, Swing, Swing)] = [
        (.knife, 9, 575, 577, 74, (613, 629, 23, 44), (581, 595, 18, 36)),
        (.hammer, 10, 579, 579, 76, (637, 659, 28, 49), (584, 613, 32, 52)),
        (.axe, 13, 577, 577, 74, (616, 635, 26, 43), (579, 598, 26, 43)),
        (.katana, 13, 579, 579, 76, (615, 625, 18, 34), (580, 597, 26, 36)),
    ]
    for (weapon, ready, key, reverse, end, tap, hold) in cases {
        for heavy in [false, true] {
            var f = RangeFixture(distance: 25)
            let row = heavy ? hold : tap
            var events = [Int]()
            for t in 1...end {
                f.meleePoll(t, weapon, heavy: heavy)
                let phase: WeaponPhase =
                    switch t {
                    case ..<ready: .raising
                    case 16..<row.end: heavy ? .heavy : .swing
                    case 66..<end: .lowering
                    case end: .lowered
                    default: .aiming
                    }
                #expect(f.scene.phase == phase, "\(weapon) hold \(heavy) tick \(t)")
                let pose = f.scene.upper.frame
                if t == 2 { #expect(pose == 568) }
                if t == ready - 1 || t == 16 || t == row.end || t == 66 { #expect(pose == key) }
                if t == 17 { #expect(pose == row.first) }
                if t == row.end - 1 { #expect(pose == row.last) }
                if t == 67 { #expect(pose == reverse) }
                if t == end - 1 { #expect(pose == 568) }
                if (17..<row.end).contains(t) { #expect(f.scene.track?.status == (heavy ? 59 : 63)) }
                for sound in f.scene.sounds where sound.sample == .attack(weapon) {
                    #expect(sound.gain == 128)
                    events.append(t)
                }
            }
            #expect(events == [row.sound])
        }
    }
}

@Test func combatMeleeChains() {
    // First/last in-range incoming key poll, transition, lower key at
    // transition, upper key, follow-up sound and both release ticks.
    let rows: [(Weapon, Int, Int, Int, Int, Int, Int, Int, Int)] = [
        (.knife, 18, 27, 28, 619, 596, 31, 53, 44),
        (.hammer, 26, 33, 34, 649, 614, 42, 67, 49),
        (.axe, 21, 29, 30, 626, 599, 34, 54, 43),
        (.katana, 18, 24, 25, 620, 598, 30, 47, 34),
    ]
    for (weapon, start, last, link, lower, upper, sound, release, single) in rows {
        // A button tap is sampled on the next poll and survives one
        // additional poll. At 17 the previous release still clears held
        // history (player_control.c 8641–8653), so that press is lost.
        for press in Set([17, 18, max(17, start - 3), max(17, start - 2), start - 1, last - 1, last, last + 1]).sorted()
        {
            let accepted = press > 17 && press + 2 >= start && press + 1 <= last
            var f = RangeFixture(distance: 25)
            var events = [Int]()
            let end = accepted ? release : single
            for t in 1...end {
                f.meleePoll(t, weapon, repeatAt: press)
                for s in f.scene.sounds where s.sample == .attack(weapon) { events.append(t) }
                guard t >= 16 else { continue }
                if t == end {
                    #expect(f.scene.phase == .aiming)
                } else if accepted && t >= link {
                    #expect(f.scene.phase == .followThrough, "\(weapon) press \(press), tick \(t)")
                    if t == link {
                        #expect(f.player.sample.frame == lower)
                        #expect(f.scene.upper.frame == upper)
                    }
                    if t == link + 1 { #expect(f.player.sample.frame == f.scene.upper.frame) }
                } else {
                    #expect(f.scene.phase == .swing)
                }
            }
            #expect(events.count == (accepted ? 2 : 1), "\(weapon) press \(press)")
            if accepted { #expect(events.last == sound) }
        }
    }
}

@Test func combatKatanaLunge() throws {
    // Controller output sampled after Player_PositionUpdate in native
    // Q12, empty lane with floor, no wall, yaw 0.
    let traces: [(Bool, Int?, [[Int]])] = [
        (
            false, nil,
            [
                [16, 0, 0], [17, 19180, 758], [18, 17880, 1465], [24, 10080, 4625],
                [25, 8780, 4972], [26, 7480, 5267], [34, 0, 5973],
            ]
        ),
        (
            true, nil,
            [
                [25, 0, 0], [26, 19180, 758], [27, 17880, 1465], [35, 7480, 5267],
                [36, 6180, 5511], [37, 4229, 5678], [43, 0, 5780],
            ]
        ),
        (
            false, 20,
            [
                [24, 10080, 4625], [25, 8780, 4972], [26, 19180, 5730],
                [27, 17880, 6437], [35, 7480, 10239], [43, 0, 10945],
            ]
        ),
    ]
    for (heavy, second, rows) in traces {
        var f = RangeFixture(distance: 25, street: try combatStreet())
        f.player.place(at: .zero, facing: 0, collision: f.collision)
        let lastTick = try #require(rows.last?.first)
        for t in 1...lastTick {
            f.meleePoll(t, .katana, heavy: heavy, repeatAt: second)
            if let row = rows.first(where: { $0[0] == t }) {
                #expect(f.player.motor?.speed == row[1], "tick \(t)")
                let travel = -f.player.position.z * 4096
                #expect(travel == Float(row[2]), "tick \(t) actual \(travel) expected \(row[2])")
            }
        }
    }
}

// ae9ba34 EUR weapon_data.c 29–56, Combat_AttackHitLineUpdate,
// Combat_MeleeHitCheck and the melee push in Combat_HitApply. One
// detected victim, clear ray, cylinder radius 512, native top/bottom
// -4608/-3584. Q12 yaw 0 pitch 1024. Sweep the origin from -3072 to
// 1024 in four steps. RNG reseeded to 1514 per case. Columns are ID,
// target Z, last reachable Z on a centred line, contact XZ, push XZ
// and randomized damage. The axe extends its box around a point.
// The hammer stops at its first hit. The slashes go on until the
// update that reaches the end of the window.
@Test func combatMeleeSweeps() throws {
    let rows = [
        (0, 1023, 2150, -493, 1171, 0, 0, 536640),
        (4, 2867, 5427, -362, 3229, 1576, 3783, 1155840),
        (6, 2662, 5427, -345, 3041, 0, 0, 4128000),
        (7, 1638, 3174, -512, 1638, 0, 0, 990720),
        (10, 1433, 2560, -493, 1581, 0, 0, 495360),
        (14, 2867, 5427, -362, 3229, 1970, 4728, 1486080),
        (16, 2662, 5427, -345, 3041, 0, 0, 4128000),
        (17, 1638, 3174, -512, 1638, 0, 0, 1114560),
        (20, 1023, 2150, -493, 1171, 0, 0, 536640),
        (24, 2867, 5427, -362, 3229, 1576, 3783, 825600),
        (26, 2662, 5427, -345, 3041, 0, 0, 4128000),
        (27, 1638, 3174, -512, 1638, 0, 0, 660480),
    ]
    let open = RangeFixture(distance: 25).collision
    func scene(_ z: Int) -> CombatTrace {
        let body = BodyVolume(center: [0, 1, -Float(z) / 4096], bottom: 0.875, top: 1.125, radius: 0.125)
        return CombatTrace(bodies: [body], collision: open)
    }
    for (weapon, base) in [(Weapon.knife, 0), (.hammer, 4), (.katana, 6), (.axe, 7)] {
        let weaponData = try #require(weapon.melee)
        for (index, swing) in [weaponData.light, weaponData.heavy, weaponData.follow].enumerated() {
            let attack = swing.attack
            let id = base + 10 * index
            let (_, z, edge, x, point, px, pz, damage) = try #require(rows.first { $0.0 == id })
            #expect(attack.rawValue == id)
            let blood = weapon == .hammer ? (index == 1 ? 4 : 3) : 2
            #expect(attack.bloodSize == blood)
            var random = CombatRandom()
            #expect(random.damageQ12(attack.damage) == damage)
            let first = attack.window.lowerBound
            let last = attack.window.upperBound
            #expect(attack.isSlash == (weapon != .hammer))
            var sweep = MeleeSweep()
            var slash = WeaponSlash()
            func reset() {
                sweep = MeleeSweep()
                slash = WeaponSlash()
                slash.request()
            }
            func probe(_ key: Int, _ x: Float, _ z: Int) -> MeleeSweep.Impact? {
                let hand: SIMD3<Float> = [x, 1, 0], tip: SIMD3<Float> = [x, 1, -1]
                guard attack.isSlash else {
                    return sweep.advance(attack, offset: key, player: .zero, hand: hand, tip: tip, trace: scene(z))
                }
                return slash.advance(
                    attack, powered: false, time: key * 4096, player: .zero, hand: hand, tip: tip, trace: scene(z)
                )?.hits.first
            }
            reset()
            #expect(probe(first - 1, 0, z) == nil)
            #expect(probe(first, -0.75, z) == nil)
            let hit = try #require(probe(first + 1, 0.25, z))
            #expect(hit.sample == 2 && hit.mask == 1)
            #expect(hit.contacts[0].point * 4096 == SIMD3<Float>(Float(x), 4096, -Float(point)))
            #expect(hit.impulse * 4096 == SIMD3<Float>(Float(px), 0, -Float(pz)))
            #expect((probe(first + 2, 0, z) != nil) == attack.isSlash)
            reset()
            #expect(probe(last - 1, 0, edge + 1) == nil)
            #expect(probe(last, 0, edge) != nil)
            #expect(probe(last, 0, edge) == nil)
            reset()
            // A first update beyond the end is clamped into the window and checks once.
            #expect(probe(last + 1, 0, z) != nil)
            #expect(probe(last + 1, 0, z) == nil)
        }
    }
}

// ae9ba34 EUR player_control.c 7891–7934, draw.c held item selection.
// Matrix products from the PAL HB_BASE parent table and HB_WEP1/2/3/9
// key bytes at the first audio update. No flex or world transform.
// Weapon, hold, second tap, poll, key, time fraction, hand and tip in Q8.
private func checkMeleeGrips(_ assets: CombatAssets) throws {
    let rows: [(Weapon, Bool, Int?, Int, Int, Int, SIMD3<Float>, SIMD3<Float>)] = [
        (.knife, false, nil, 23, 616, 3264, [37, -377, 107], [57, -418, 115]),
        (.knife, true, nil, 18, 581, 3240, [31, -260, 18], [1, -281, 82]),
        (.knife, false, 22, 31, 597, 3680, [-65, -349, 24], [-41, -382, 7]),
        (.hammer, false, nil, 28, 644, 3404, [28, -433, 44], [-15, -533, -141]),
        (.hammer, true, nil, 32, 597, 212, [0, -430, 28], [-11, -420, -188]),
        (.hammer, false, 27, 42, 619, 256, [-87, -414, 52], [-68, -616, -20]),
        (.axe, false, nil, 26, 623, 488, [33, -388, 101], [94, -512, 93]),
        (.axe, true, nil, 26, 586, 488, [-12, -461, -2], [-111, -433, -111]),
        (.axe, false, 24, 34, 601, 3472, [-100, -326, -21], [-138, -322, -167]),
        (.katana, false, nil, 18, 615, 2592, [3, -245, 90], [-106, -205, 53]),
        (.katana, true, nil, 26, 588, 3682, [29, -396, 79], [97, -539, -7]),
        (.katana, false, 20, 30, 601, 672, [84, -420, 83], [4, -435, -76]),
    ]
    for (weapon, hold, second, tick, key, fraction, hand, tip) in rows {
        var f = RangeFixture(distance: 25)
        for t in 1...tick {
            f.meleePoll(t, weapon, heavy: hold, repeatAt: second)
        }
        let arm = assets[weapon]
        let pose = f.scene.upper
        #expect(pose.frame == key && pose.fraction * 4096 == Float(fraction))
        #expect(f.player.sample.frame == key && f.player.sample.fraction == pose.fraction)
        let reach = weapon == .knife && hold ? 2048 : nil
        let actual = arm.anchors(
            hero: assets.hero, locomotion: f.player.sample, upper: pose,
            position: .zero, heading: 0, pitch: 0, yaw: 0, reach: reach)
        let native = SIMD3<Float>(256, -256, -256)
        #expect(actual.hand * native == hand)
        #expect(actual.tip * native == tip)
        #expect(arm.model.name == String(describing: weapon).uppercased())
        #expect(arm.model.texturePath == (weapon == .katana ? "ITEM/KATANA.TIM" : "CHARA/HERO.TIM"))
    }
}

@Test(.needsDisc)
func combatStreetMelee() throws {
    let assets = try TestDisc.combatAssets()
    try checkMeleeGrips(assets)
    var world = try World(map: TestDisc.map(.opening, loadStory: false), combatAssets: assets)
    for (weapon, swing, impact) in [
        (Weapon.knife, 1293, 1297), (.hammer, 1294, 1296),
        (.axe, 1295, 1296), (.katana, 1298, 1297),
    ] {
        var prior: [CombatSound]?
        for hz in [120, 30] {
            world.combatKey(.select(weapon), down: true)
            world.combatKey(.aim, down: true)
            var sounds: [CombatSound] = []
            for t in 1...(hz * 3 / 2) {
                if t == hz / 2 + 1 {
                    world.combatKey(.attack, down: true)
                    world.combatKey(.attack, down: false)
                }
                world.advance(seconds: 1.0 / Double(hz), controls: [], running: false)
                sounds += world.combat?.sounds ?? []
            }
            let status = try #require(world.combat?.status)
            #expect(status.weapon == weapon && status.rounds == nil && status.reserve == nil)
            #expect(CombatSound.Sample.impact(weapon).id == impact)
            #expect(sounds.filter { $0.sample.id == swing }.count == 1, "\(weapon) \(hz)")
            if let prior { #expect(prior == sounds) }
            prior = sounds
            world.reset()
            #expect(world.combat?.status.enemies == 2 && world.combat?.status.weapon == .handgun)
        }
    }
}

// ae9ba34 EUR player_control.c 4901–4935 and 8686–8711, plus both
// controllers and Player_PositionUpdate. Hold Z until poll 22 and
// walk from poll 16, or turn right for five polls. vCount 625.
@Test func combatMeleeStance() throws {
    let walk = [[16, 0, 0], [17, 1951, 77], [18, 1951, 154], [21, 5734, 611], [22, 5734, 837], [30, 5734, 2645]]
    let braced = [[16, 0, 0], [21, 0, 0], [22, 0, 0], [23, 0, 0], [24, 0, 0], [28, 3902, 385], [30, 5734, 837]]
    let cases: [(Weapon, [[Int]], Int, Int, Int)] = [
        (.knife, walk, 2091, 382, 386), (.hammer, braced, 3137, 579, 618),
        (.axe, walk, 2614, 480, 502), (.katana, braced, 2614, 480, 502),
    ]
    for (weapon, rows, pivot, at20, at21) in cases {
        for moving in [Control.forward, .right, .backward, .stepRight, .stepLeft] {
            var f = RangeFixture(distance: 25, street: try combatStreet())
            f.player.place(at: .zero, facing: 0, collision: f.collision)
            f.tap(.select(weapon))
            f.scene.key(.aim, down: true)
            for t in 1...30 {
                if t == 22 && moving == .forward { f.scene.key(.aim, down: false) }
                let buttons: Set<Control> = t < 16 || (moving == .right && t > 20) ? [] : [moving]
                f.scene.tick(
                    CombatStep(vCount: 625), player: &f.player, controls: buttons,
                    running: false, collision: f.collision)
                let travel = -Int(f.player.position.z * 4096)
                if moving == .right {
                    if t == 16 || t == 20 { #expect(f.player.motor?.speed == pivot) }
                    if t == 20 || t == 21 {
                        #expect(f.player.motor?.yaw == 350)
                        #expect(travel == (t == 20 ? at20 : at21), "\(weapon) \(travel) at \(t)")
                    }
                } else if moving == .forward, let row = rows.first(where: { $0[0] == t }) {
                    #expect(f.player.motor?.speed == row[1])
                    #expect(travel == row[2], "\(weapon) \(travel) at \(t)")
                } else if moving == .backward && t == 21 {
                    #expect(travel == (weapon == .hammer || weapon == .katana ? 0 : -789))
                } else if moving == .stepRight || moving == .stepLeft {
                    let x = Int(f.player.position.x * 4096) * (moving == .stepLeft ? -1 : 1)
                    if weapon == .hammer || weapon == .katana {
                        #expect(x == 0)
                    } else if t == 22 || t == 23 || t == 24 {
                        #expect(x == [0, 77, 231][t - 22])
                    }
                }
            }
        }
    }
}

// Practice shortcut. Keep aim held while changing from a locked
// firearm to each melee bank and back. Neither the old row nor the
// prior target should force a firearm-only status on the new bank.
@Test func combatMeleeSelection() {
    for weapon in [Weapon.knife, .hammer, .axe, .katana, .pipe] {
        var f = RangeFixture(distance: 6)
        f.scene.key(.aim, down: true)
        f.advance(100)
        #expect(f.scene.target == 0)
        f.tap(.select(weapon))
        f.advance(80)
        #expect(f.scene.status.weapon == weapon && f.scene.target == nil)
        #expect(f.scene.phase == .aiming && f.scene.track?.status == 57)
        f.tap(.select(.handgun))
        f.advance(90)
        #expect(f.scene.status.weapon == .handgun && f.scene.status.rounds == 15)
        #expect(f.scene.phase == .aiming && f.scene.target == 0)
    }
}
