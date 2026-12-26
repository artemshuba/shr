import Foundation
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// ae9ba34 EUR Player 2395–2510, 7015–7429, 8160–8171 and
// func_8007FB94. PAL MAP0_S00 +0x38/+0x3c, status_2 210–213.
// Unlocked, Q12 delta 164. The 10/s link takes three polls. The 15/s
// active row advances 2460 units per poll, reaching +14 on the 24th
// or +12 on the 20th. The next control pass sees the terminal key.
@Test func combatDamageRecovery() {
    for (heading, start, end, terminal) in [
        (0, 737, 751, 27), (1024, 777, 789, 23),
        (2048, 718, 732, 27), (3072, 758, 770, 23),
    ] {
        var hurt = PlayerInjury()
        hurt.contact(10 * 4096, from: 0)
        #expect(hurt.health == 409600 && hurt.animation == nil)
        #expect(hurt.receive(heading: heading, changingGait: false) == true)
        #expect(hurt.health == 327680 && hurt.attacker == nil)
        for poll in 1...terminal {
            if poll == 7 {
                hurt.contact(9 * 4096, from: 1)
                #expect(hurt.receive(heading: heading + 1024, changingGait: false) == false)
                #expect(hurt.health == 253952)
            }
            #expect(hurt.advance(delta: 164) == nil)
            if poll == 2 { #expect(hurt.animation?.blend == 3280) }
            if poll == 3 { #expect(hurt.animation?.active == true && hurt.animation?.key == start) }
            if poll == 4 { #expect(hurt.animation?.time == 2460) }
            if poll == 7 { #expect(hurt.animation?.key == start + 2) }
            if poll == terminal - 1 { #expect(hurt.animation?.key == end - 1) }
        }
        #expect(hurt.animation?.key == end && hurt.reacting)
        #expect(hurt.advance(delta: 0) == nil && hurt.reacting)
        _ = hurt.advance(delta: 164)
        #expect(!hurt.reacting && hurt.protection == terminal * 164)
        // The flag suppresses Groaner_ControlRunForward's next jump.
        // Expiry is strict > 2.5 seconds, not >= or the end of the clip.
        _ = hurt.advance(delta: 10239 - terminal * 164)
        #expect(hurt.protection == 10239)
        _ = hurt.advance(delta: 1)
        #expect(hurt.protection == 10240)
        _ = hurt.advance(delta: 1)
        #expect(hurt.protection == nil)
    }
    let edges = [(512, 737, 777), (1536, 777, 718), (2560, 718, 758), (3584, 758, 737)]
    for (angle, before, at) in edges {
        #expect(PlayerInjury.reaction(angle - 1).keys.lowerBound == before)
        #expect(PlayerInjury.reaction(angle).keys.lowerBound == at)
        #expect(PlayerInjury.reaction(angle + 1 - 4096).keys.lowerBound == at)
    }
    for excess in [0, 1] {
        var fatal = PlayerInjury()
        fatal.contact(30 * 4096, from: 0)
        fatal.contact(20 * 4096 + excess, from: 1)
        #expect(fatal.receive(heading: 0, changingGait: true) == false)
        #expect(fatal.attacker == 1 && fatal.pending == 50 * 4096 + excess)
        #expect(fatal.receive(heading: 0, changingGait: false) == true)
        #expect(fatal.hp == 0 && fatal.health == -excess)
        #expect(fatal.animation?.key == 678 && !fatal.reacting)
        var cues: [Int] = []
        for poll in 1...95 {
            if let cue = fatal.advance(delta: 164) {
                cues.append(poll)
                #expect(cue == (poll == 34 ? .collapse : .ground))
            }
        }
        // 3 link + ceil(12 or 32 * 4096 / 1640) + one reading poll.
        #expect(cues == [34, 84] && fatal.animation?.key == 713)
    }
}

/// Player_ExtraStateSet leaves exhaustionTimer alone, so a blow gives Harry no breath back.
@Test func blowLeavesHarryTired() throws {
    var f = RangeFixture(distance: 20, second: [-5.5, -120])
    f.advance(240, controls: [.forward, .left], running: true)
    let tired = try #require(f.player.locomotion?.exhaustion.timer)
    #expect(tired > 4096)

    f.scene.injury.contact(4096, from: 1)
    f.advance(1)
    #expect(f.scene.reacting && f.player.locomotion == nil)
    for _ in 0..<240 where f.scene.reacting { f.advance(1) }
    #expect(f.player.locomotion?.exhaustion.timer == tired)
}

/// Player_LowerBodyUpdate 4953 turns his legs only once HarryAnim_Idle is active, after a link of 0.2 s. His heading
/// turns at once, Player_CharaRotate.
@Test func harryStandsUpBeforeHeTurns() {
    var f = RangeFixture(distance: 20, second: [-5.5, -120])
    f.scene.injury.contact(4096, from: 1)
    f.advance(1)
    for _ in 0..<240 where f.scene.reacting { f.advance(1) }
    let yaw = f.player.yaw
    #expect(f.player.leftReaction == .torso && f.player.previous?.frame == 732)

    f.advance(23, controls: [.left])
    #expect(f.player.action == .idle && f.player.leftReaction == .torso && f.player.yaw != yaw)
    f.advance(4, controls: [.left])
    #expect(f.player.action == .turnLeft && f.player.leftReaction == nil)
}

// ae9ba34 EUR GameState_InGame_Update 161–183, Combat_HitApply,
// Player_Update 885–928, Player_ReceiveDamage and Player_ExtraStateSet.
// Inject the NPC's queued, already rolled contact after player processing
// on t-1, t or t+1. The poll at t can commit only in the latter two cases.
// This isolates the interruption from the leap geometry and random draws.
@Test func combatActionInterruption() {
    func interrupt(_ f: inout RangeFixture, at contact: Int) {
        let hp = f.scene.hp
        f.scene.injury.contact(10 * 4096, from: 1)
        #expect(f.scene.hp == hp)
        f.advance(1)
        #expect(f.scene.hp == hp - 20 && f.scene.reacting)
        #expect(f.scene.phase == .lowered && f.scene.target == nil)
        #expect(f.scene.sound == nil && f.scene.spatial.filter { $0.cue == .bite }.count == 1)
        #expect(f.scene.injury.animation?.key == 718)
        // The player clock retains the fractional Q12 remainder. Use
        // absolute rational ticks to locate link and terminal boundaries.
        func tick(_ start: Int, elapsed: Int) -> Int {
            ((start * 4096 / 120 + elapsed) * 120 + 4095) / 4096
        }
        let linked = tick(contact, elapsed: 410)
        let terminal = tick(linked, elapsed: 3823)  // ceil(14 * 4096/15)
        f.advance(terminal - contact - 1, controls: [.left])
        #expect(f.scene.fullBody?.frame == 732 && f.player.action == .idle)
        f.advance(1, controls: [.left])
        #expect(!f.scene.reacting && f.player.action == .idle)
        f.advance(1, controls: [.left])
        #expect(f.player.leftReaction == .torso && f.scene.phase == .lowered)
    }

    for shift in -1...1 {
        let committed = shift >= 0
        for weapon in [Weapon.handgun, .shotgun] {
            let pistol = weapon == .handgun
            let n = pistol ? 15 : 6
            let t = 51 + shift
            var shot = RangeFixture(distance: 2, second: [-5.5, -120])
            shot.scene.ammunition.unlimited = false
            shot.tap(.select(weapon))
            shot.tap(.attack)
            shot.advance(t)
            #expect((shot.scene.sound == .attack(weapon)) == (shift == 0))
            #expect((shot.scene.effects.flash != nil) == committed)
            #expect((shot.scene.dogs[0].hp < 210) == committed)
            let after = shot.scene.dogs[0].healthQ12
            interrupt(&shot, at: t)
            #expect(shot.scene.status.rounds == (committed ? n - 1 : n))
            #expect(shot.scene.status.reserve == n && shot.scene.dogs[0].healthQ12 == after)

            // After selection, R requests a reload. The two link ticks
            // precede 213 or 255 active updates, then the transfer.
            var transfer = RangeFixture(distance: 25, second: [-5.5, -120])
            transfer.scene.ammunition = CombatAmmunition(
                unlimited: false,
                inventory: [
                    weapon: .init(loaded: n - 2, reserve: 1)
                ])
            let when = (pistol ? 217 : 259) + shift
            transfer.tap(.select(weapon))
            transfer.advance(1)
            transfer.tap(.reload)
            transfer.advance(when - 1)
            // Selection and manual reload use separate key events.
            #expect(transfer.scene.status.reloading == (shift <= 0))
            transfer.advance(1)
            #expect(transfer.scene.status.reloading == !committed)
            interrupt(&transfer, at: when + 1)
            #expect(transfer.scene.status.rounds == (committed ? n - 1 : n - 2))
            #expect(transfer.scene.status.reserve == (committed ? 0 : 1))
            #expect(!transfer.scene.status.reloading)
        }
        for stomp in [false, true] {
            var f = RangeFixture(distance: 0.6, health: 165, second: [-5.5, -120])
            f.tap(.attack)
            f.advance(270)
            f.scene.key(.attack, down: true)
            if !stomp { f.scene.key(.attack, down: false) }
            let start = stomp ? 288 : 279
            f.advance(start - 270)
            f.scene.key(.attack, down: false)
            let delay = (stomp ? 74 : 105) + shift
            f.advance(delay)
            #expect((f.scene.dogs[0].hp == 0) == committed)
            #expect(f.scene.spatial.contains { $0.cue == .finish } == (shift == 0))
            interrupt(&f, at: start + delay)
            #expect((f.scene.dogs[0].hp == 0) == committed)
            #expect(f.scene.status.rounds == 14)
        }
    }
}

@Test func combatBiteAndDeath() {
    var f = RangeFixture(distance: 0.55)
    // Isolated EUR Anim_BlendLinear / Anim_PlayOnce with PAL tracks,
    // starting windup at t=2. Key 214 at t=47, key 222 at t=88.
    f.advance(87)
    #expect(f.scene.dogs[0].sample.frame == 221)
    #expect(f.scene.hp == 100)
    f.advance(1)
    // Groaner_ControlJumpAttack reads this key on the next update.
    #expect(f.scene.dogs[0].sample.frame == 222)
    #expect(f.scene.injury.pending == 0)
    f.advance(1)
    #expect(f.scene.hp == 100 && f.scene.injury.pending == 43580)
    #expect(!f.scene.spatial.contains { $0.cue == .bite })
    f.advance(1)
    #expect(f.scene.hp == 79 && f.scene.injury.health == 409600 - 2 * 43580)
    #expect(f.scene.spatial.map { $0.cue } == [.bite] && f.scene.noise == 32)
    #expect(f.scene.fullBody?.frame == 718 && f.scene.actionBlend < 1)
    // Host Q12 elapsed from t=89. Link ends at 101, final key 213.
    f.advance(10)
    #expect(f.scene.actionBlend < 1 && f.scene.injury.pending == 0)
    f.advance(1)
    #expect(f.scene.actionBlend == 1 && f.scene.fullBody?.frame == 718)
    f.advance(111)
    #expect(f.scene.fullBody?.frame == 731)
    f.advance(1)
    #expect(f.scene.reacting && f.scene.fullBody?.frame == 732)
    f.advance(1)
    #expect(f.scene.fullBody == nil)
    for _ in 0..<170 {
        f.advance(1)
        #expect(!f.scene.dogs.contains { $0.attacking })
    }
    for _ in 0..<12000 where f.scene.hp > 0 { f.advance(1) }
    #expect(f.scene.fall?.frame == 678)
    var sounds: [CombatCue] = []
    for _ in 0..<450 {
        let before = f.scene.fall?.frame
        f.advance(1)
        for event in f.scene.spatial {
            #expect(before == (event.cue == .collapse ? 690 : 710))
            sounds.append(event.cue)
        }
    }
    #expect(sounds == [.collapse, .ground])
    #expect(f.scene.hp == 0 && f.scene.fall?.frame == 713)
    f.tap(.attack)
    f.advance(80)
    #expect(f.scene.status.rounds == 15)
}

// ae9ba34 EUR Groaner_Init, sharedFunc_800E33DC_2_s00, Groaner_ControlStun.
// Use the first three LCG outputs (26962, 19794, 15330) at Normal, flag 134 clear.
@Test func combatDirectionalKnockdown() {
    var random = CombatRandom()
    let stats = GroanerStats(random: &random)
    #expect(stats.healthQ12 == 210 * 4096 + 26962)
    #expect(stats.speedQ12 == (4322 * 3276) >> 12)
    let collision = RangeFixture(distance: 4).collision
    // Isolated EUR Anim_BlendLinear and Anim_PlayOnce, PAL +0x254f8.
    // 16/s front/right entry takes 8 updates. Left uses 32/s (4).
    for (heading, recoil, fall, duration, stunned, death) in [
        (Float.pi, 19, 39, 151, 78, 0), (-Float.pi / 2, 114, 134, 128, 165, 94),
        (Float.pi / 2, 268, 288, 124, 319, 244),
    ] {
        var time = NativeSteps()
        var dog = Groaner([0, 0], collision: collision, stats: stats)
        dog.hit(damageQ12: stats.healthQ12 - 100 * 4096 - 1, heading: heading)
        #expect(dog.sample.next == recoil && dog.control == .recoil)
        dog.hit(damageQ12: 1, heading: heading)
        #expect(dog.sample.next == fall && dog.playback.linking)
        for _ in 1..<duration {
            dog.advance(
                time.next(), towards: [0, 0, -2], awake: true, canAttack: true,
                collision: collision, random: &random)
        }
        #expect(dog.phase == .fall)
        dog.advance(
            time.next(), towards: [0, 0, -2], awake: true, canAttack: true,
            collision: collision, random: &random)
        #expect(dog.sample.next == stunned && dog.hp == 100 && dog.playback.alpha == 0)
        dog.hit(damageQ12: 100 * 4096, heading: 0)
        #expect(dog.phase == .stunned)
        dog.advance(
            time.next(), towards: [0, 0, -2], awake: true, canAttack: true,
            collision: collision, random: &random)
        #expect(dog.sample.next == death && dog.phase == .dying)
        #expect(dog.collidable)
        dog.advance(
            time.next(), towards: [0, 0, -2], awake: true, canAttack: true,
            collision: collision, random: &random, targeted: true)
        #expect(dog.collidable && dog.healthQ12 == 0)
        dog.advance(
            time.next(), towards: [0, 0, -2], awake: true, canAttack: true,
            collision: collision, random: &random)
        #expect(!dog.collidable && dog.healthQ12 == -1)
    }
}

// Player_UpperBodyMainUpdate 4302–4326 reads attack before shoot.
// After tick 270 the next four nominal polls are 274, 279, 284, 288.
@Test func combatFinishingWindows() {
    for polls in [1, 3, 4, 5] {
        let stomp = polls >= 4
        var f = RangeFixture(distance: 0.6, health: 165)
        f.tap(.attack)
        f.advance(270)
        #expect(f.scene.dogs[0].phase == .stunned)
        #expect(f.scene.dogs[0].hp > 0)
        f.scene.key(.attack, down: true)
        // The keyboard adapter retains a tap shorter than a poll.
        if polls == 1 { f.scene.key(.attack, down: false) }
        f.advance(polls == 1 ? 8 : 17)
        #expect(f.scene.fullBody == nil)
        if polls == 3 { f.scene.key(.attack, down: false) }
        f.advance(1)
        #expect(f.scene.fullBody?.frame == (stomp ? 485 : 457))
        if polls == 5 { f.advance(5) }
        f.scene.key(.attack, down: false)
        // The 5/s link discards overshoot. Isolated Anim_BlendLinear and
        // Anim_PlayOnce at floor(t * 4096 / 120) reach the active row at
        // +25. Base t=279 for one poll, t=288 otherwise. The key is read
        // by func_80070DF0 one update after first appearing on screen.
        let request = stomp ? 74 : (polls == 1 ? 105 : 104)
        f.advance(24 - (polls == 5 ? 5 : 0))
        #expect(f.scene.actionBlend == 4095.0 / 4096)
        f.advance(1)
        #expect(f.scene.actionBlend == 1)
        f.advance(request - 27)
        #expect(f.scene.fullBody?.frame == (stomp ? 492 : 469))
        #expect(f.scene.dogs[0].hp > 0)
        f.advance(1)
        #expect(f.scene.fullBody?.frame == (stomp ? 493 : 470))
        #expect(f.scene.dogs[0].hp > 0)
        f.advance(1)
        #expect(f.scene.fullBody?.frame == (stomp ? 493 : 470))
        #expect(f.scene.dogs[0].hp == 0)
        #expect(f.scene.spatial.contains { $0.cue == .finish })
        #expect(f.scene.status.rounds == 14)
        f.advance(1)
        #expect(!f.scene.spatial.contains { $0.cue == .finish })
    }
}

@Test func combatJumpExclusionAndTiming() {
    var f = RangeFixture(distance: 1, second: [-5, -146])
    f.advance(2)
    #expect(f.scene.dogs.map { $0.phase } == [.windup, .circle])
    f.advance(38)
    #expect(f.scene.dogs[0].playback.motion == .windup)
    f.advance(1)
    #expect(f.scene.dogs[0].playback.motion == .jump && f.scene.dogs[0].sample.frame == 362)
    f.advance(5)
    #expect(f.scene.dogs[0].playback.linking)
    f.advance(1)
    #expect(f.scene.dogs[0].sample.frame == 214)
    // Control requests the jump sound on t=42. Add 1228 Q12 units.
    f.advance(30)
    #expect(f.scene.spatial.allSatisfy { $0.cue != .leap })
    f.advance(1)
    #expect(f.scene.spatial.contains { $0.cue == .leap })
    for _ in 0..<240 {
        f.advance(1)
        #expect(f.scene.dogs.filter { $0.attacking }.count <= 1)
    }
    #expect(f.scene.hp == 100)
}

// EUR ae9ba34 func_80070DF0 565–645 and arms/legs rows 48–51. Isolated
// with step 162, a fixed incoming right foot at zero, targets X=±2048,
// Z=2048, initial yaw zero and key 503. Math_ShortestAngleGet is original,
// sine and ratan2 use host rounding. Compare the incoming box and outgoing
// pose separately. Release clears the slot before the NPC death update.
@Test func combatFinisherPlayback() {
    for stomp in [false, true] {
        let move = FinishingMove(slot: 1, action: stomp ? .stomp : .kick)
        var action = FinisherPlayback(move, from: 503)
        let step = CombatStep(vCount: 625)
        let bearing = stomp ? 3584 : 512
        let hit = stomp ? 18 : 24
        let end = stomp ? 29 : 42
        let keys = stomp ? [493, 494, 495] : [470, 471, 472]
        let fractions = stomp ? [2872, 2016, 1160] : [1832, 976, 120]
        let offsets: [SIMD2<Int>] =
            stomp ? [[-334, -302], [-395, -357], [-455, -412]] : [[-547, 495], [-607, 551], [-668, 606]]
        var heading = 0
        for tick in 1...end {
            if tick == hit {
                let frozen = action.advance(CombatStep(vCount: 0), heading: heading, bearing: bearing)
                #expect(frozen.yaw == heading && frozen.offset == nil)
                #expect(action.box == offsets[0])
            }
            let update = action.advance(step, heading: heading, bearing: bearing)
            heading = update.yaw
            #expect(heading == ((stomp ? -96 : 96) * min(5, tick)) & 4095)
            if tick <= 5 {
                #expect(action.footPose.frame == 503 && action.playback.blend == tick * 810)
            } else if tick == 6 {
                #expect(action.footPose.frame == (stomp ? 485 : 457) && action.playback.time == 0)
            }
            if (hit - 1...hit + 1).contains(tick) {
                let i = tick - hit + 1
                #expect(action.playback.key == keys[i] && action.playback.time & 4095 == fractions[i])
                #expect(action.box == offsets[i])
                let player = ActorCylinder.harry([2, 0, 1], box: action.box)
                #expect(player.point == [2, 1])
                #expect(player.inner?.center.x == 2 + Float(offsets[i].x) / 4096)
                #expect(player.inner?.center.z == 1 - Float(offsets[i].y) / 4096)
            }
            if tick < hit { #expect(update.offset == nil) }
            // The incoming key opens the window, and Player_CombatUpdate sees the advanced one.
            if tick == hit { #expect(update.offset == (stomp ? 9 : 14)) }
            #expect(action.released == (tick == end))
            #expect(action.slot == (tick == end ? nil : 1))
            if tick >= end - 1 { #expect(action.playback.complete) }
        }
        #expect(action.box == .zero)
    }
    for (angle, expected) in [(95, 0), (96, 96), (97, 96), (-95, 0), (-96, 4000), (-97, 4000), (2048, 4000)] {
        var action = FinisherPlayback(FinishingMove(slot: 0, action: .kick), from: 503)
        #expect(action.advance(CombatStep(vCount: 625), heading: 0, bearing: angle).yaw == expected)
    }
}

// ae9ba34 EUR func_80070DF0, Anim_PlayOnce and Anim_BlendLinear, then Combat_AttackPerform and
// Combat_AttackCleanup with rows 8 and 9 of weapon_data.c. Isolated with an exact 25 or 120 Hz
// schedule in Q12 and no hits. Tick 0 is the first update of the move. The last check is on the
// update whose advanced time reaches the end of the window. The next one still submits the
// attack for the last incoming key, and gets no check.
@Test(arguments: [25, 120], [FinishingMove.Action.kick, .stomp])
func combatFinisherChecks(hz: Int, action: FinishingMove.Action) {
    let (checked, release) =
        switch (hz, action) {
        case (25, .kick): (23...30, 40)
        case (25, .stomp): (17...22, 28)
        case (_, .kick): (104...144, 188)
        case (_, .stomp): (74...103, 128)
        }
    let empty = CombatTrace(bodies: [], collision: RangeFixture(distance: 2).collision)
    let line = MeleeLine(hand: [0, 0.4, 0], direction: [0, 0, 1])
    var move = FinisherPlayback(FinishingMove(slot: 0, action: action), from: 503)
    var sweep = MeleeSweep()
    var checks = [Int]()

    for tick in 0...release {
        let delta = (tick + 1) * 4096 / hz - tick * 4096 / hz
        let update = move.advance(CombatStep(delta: delta, control: delta), heading: 0, bearing: 0)
        if let offset = update.offset, !sweep.finished {
            checks.append(tick)
            #expect(sweep.finish(move.strike, offset: offset, player: .zero, line: line, trace: empty) == nil)
        }
        #expect(sweep.finished == (tick >= checked.upperBound))
        #expect((move.weaponAttack == move.strike) == (checked.lowerBound..<release).contains(tick))
        #expect(move.released == (tick == release))
    }
    #expect(checks == Array(checked))
}

@Test func combatFinisherExit() {
    for stomp in [false, true] {
        var f = RangeFixture(distance: 0.6, health: 165, second: [-5.5, -120])
        f.tap(.attack)
        f.advance(270)
        f.scene.key(.attack, down: true)
        if !stomp { f.scene.key(.attack, down: false) }
        f.advance(stomp ? 18 : 9)
        f.scene.key(.attack, down: false)
        #expect(f.scene.actionFrom != nil && f.scene.actionBlend == 0)
        f.advance(stomp ? 127 : 187)
        let end = stomp ? 502 : 484
        #expect(f.scene.fullBody?.frame == end && f.scene.finisher?.slot == 0)
        #expect(f.scene.dogs[0].healthQ12 == 0)
        f.advance(1)
        #expect(f.scene.finisher?.slot == nil && f.scene.fullBody?.frame == end)
        #expect(f.scene.dogs[0].healthQ12 == -1)
        f.advance(1, controls: [.forward])
        #expect(f.scene.finisher == nil && f.scene.fullBody == nil)
        // In the reference, state None first links both masks to 503,
        // even with Forward already held. Then WalkForward can enter.
        #expect(f.player.sample.frame == end)
        #expect(f.player.sample.next == 503)
        #expect(f.player.sample.fraction == 170.0 / 4096)
        f.advance(22, controls: [.forward])
        #expect(f.player.sample.frame == end)
        f.advance(2, controls: [.forward])
        #expect(f.player.sample.frame == 503)
        f.advance(8, controls: [.forward])
        #expect(f.player.action == .walk && f.player.speed > 0)
        #expect(f.scene.status.rounds == 14 && f.scene.target == nil)
    }
}

// ae9ba34 EUR. Isolated Groaner_Init (MAP2_S00), Rng_Rand16,
// Savegame_EnemyStateUpdate and player_control.c 7373–7391, 8159–8172.
// Two successive slots. Only event 134 and mapIdx are supplied. No
// control, voice or FX calls between spawn and the two save decisions.
@Test func combatDifficulty() {
    func pair(
        _ mode: CombatDifficulty, seed: UInt32, early: [Int], later: [Int],
        afterSpawn: UInt32, remaining: Int, afterFalls: UInt32
    ) {
        for flag in [false, true] {
            var random = CombatRandom(seed: seed, recording: true)
            let rules = CombatRules(difficulty: mode, laterTown: flag)
            let a = GroanerStats(random: &random, rules: rules)
            let b = GroanerStats(random: &random, rules: rules)
            #expect(a.healthQ12 == early[0] && b.healthQ12 == early[2])
            #expect([a.speedQ12, b.speedQ12] == (flag ? later : [early[1], early[3]]))
            #expect(random.seed == afterSpawn)
            #expect(random.draws?.count == (mode == .easy ? 4 : 6))
            var mask = 3
            if mode.removesEnemy(random: &random) { mask &= ~1 }
            if mode.removesEnemy(random: &random) { mask &= ~2 }
            #expect(mask == remaining)
            #expect(random.seed == afterFalls)
        }
    }
    pair(
        .easy, seed: 1514, early: [887122, 3132, 875490, 3064], later: [3524, 3447],
        afterSpawn: 3052196542, remaining: 0, afterFalls: 3052196542)
    pair(
        .normal, seed: 1514, early: [887122, 3456, 883446, 3475], later: [3889, 3910],
        afterSpawn: 2817757344, remaining: 0, afterFalls: 2817757344)
    pair(
        .hard, seed: 1514, early: [887122, 4862, 883446, 4888], later: [4862, 4888],
        afterSpawn: 2817757344, remaining: 1, afterFalls: 2987664082)
    // 3 doubles only on Hard. 7 doubles the second slot on both modes.
    pair(
        .normal, seed: 3, early: [867933, 3445, 885683, 3216], later: [3876, 3619],
        afterSpawn: 3714889393, remaining: 0, afterFalls: 3714889393)
    pair(
        .hard, seed: 3, early: [1735866, 4846, 885683, 4524], later: [4846, 4524],
        afterSpawn: 3714889393, remaining: 0, afterFalls: 1668571147)
    pair(
        .normal, seed: 7, early: [867984, 3152, 1781070, 3386], later: [3547, 3810],
        afterSpawn: 3675562389, remaining: 0, afterFalls: 3675562389)
    pair(
        .hard, seed: 7, early: [867984, 4434, 1781070, 4763], later: [4434, 4763],
        afterSpawn: 3675562389, remaining: 2, afterFalls: 228089999)

    for (mode, gate, town) in [(CombatDifficulty.easy, 20480, 3752), (.normal, 10240, 5003), (.hard, 7372, 7504)] {
        for location in [Location.opening, .town] {
            var injury = PlayerInjury(difficulty: mode, location: location)
            injury.contact(5003, from: 0)
            #expect(injury.receive(heading: 0, changingGait: false) == true)
            #expect(injury.health == 409600 - (location == .opening ? 10006 : town))
            for _ in 1...28 { _ = injury.advance(delta: 164) }
            #expect(!injury.reacting && injury.protection == 4428)
            _ = injury.advance(delta: gate - 4429)
            #expect(injury.protection == gate - 1)
            _ = injury.advance(delta: 1)
            #expect(injury.protection == gate)
            _ = injury.advance(delta: 0)
            #expect(injury.protection == gate)
            _ = injury.advance(delta: 1)
            #expect(injury.protection == nil)
        }
    }
}

// ae9ba34 sharedFunc_800E33DC_2_s00, npc_main.c:20–26. Seeds
// produce 1227, 1228 and 1229 on the first Rng_RandQ12 respectively.
@Test func combatFallPersistence() {
    let arena = RangeFixture(distance: 6).collision
    for (seed, removed) in [(3951, false), (1369, true), (2573, true)] {
        var random = CombatRandom(seed: UInt32(seed), recording: true)
        random.actor = 1
        var dog = Groaner([0, 0], collision: arena, stats: GroanerStats(healthQ12: 210 * 4096, speedQ12: 4096))
        func step(_ count: Int) {
            dog.advance(
                CombatStep(vCount: count), towards: [0, 0, 6], awake: true, canAttack: true,
                collision: arena, random: &random, difficulty: .hard)
        }
        dog.hit(damageQ12: 110 * 4096, heading: 0)
        step(0)
        #expect(dog.phase == .fall && !dog.isCrossedOff && random.draws?.count == 0)
        step(625)
        #expect(dog.hp == 100 && dog.isCrossedOff == removed)
        #expect(random.draws?.first?.caller == .enemyState && random.draws?.first?.actor == 1)
        dog.hit(damageQ12: 100 * 4096, heading: 0)
        for _ in 1...120 { step(625) }
        #expect(dog.hp == 0 && dog.isCrossedOff == removed)
        #expect(random.draws?.filter { $0.caller == .enemyState }.count == 1)
    }
}

@Test func combatHeadReaction() throws {
    // Player_ReceiveDamage 7211–7214 records the attack even when a
    // gait transition defers it. Death takes precedence over that row.
    var injury = PlayerInjury()
    injury.contact(4096, from: 0, attack: 42)
    let delayed = injury.receive(heading: 2048, changingGait: true)
    #expect(!delayed)
    #expect(injury.pending == 4096 && injury.animation == nil)
    let accepted = injury.receive(heading: 2048, changingGait: false)
    #expect(accepted)
    #expect(injury.animation?.clip.keys == 801...815 && injury.headReaction)
    _ = injury.advance(delta: 163)
    let key = injury.animation?.key
    injury.contact(4096, from: 0, attack: 40)
    let repeatHit = injury.receive(heading: 0, changingGait: false)
    #expect(!repeatHit)
    #expect(injury.animation?.key == key && injury.headReaction && injury.hp == 96)
    injury.contact(50 * 4096, from: 0, attack: 41)
    _ = injury.receive(heading: 0, changingGait: false)
    #expect(injury.dead && !injury.headReaction && injury.animation?.clip.keys == 678...713)

    let street = try combatStreet(), step = CombatStep(vCount: 630)
    var player = TownPlayer(collision: street)
    player.place(at: .zero, facing: 0, collision: street)
    player.stage(.idle, seconds: 0, speed: 3, collision: street)
    player.startInjury(momentum: .stumble, collision: street)
    player.moveDuringInjury(step, momentum: .stumble, actors: [], collision: street)
    // 3.0 Q12 minus (1638 * 163 / 136) / 2, then integrate.
    #expect(player.speed * 4096 == 11307 && player.position.z * 4096 == -449)
    for _ in 0..<12 {
        player.moveDuringInjury(step, momentum: .stumble, actors: [], collision: street)
    }
    #expect(player.speed == 0)
}

/// Player_ReceiveDamage 7085–7345 and the end of the damage states in Player_LogicUpdate. The bite of a Bloodsucker
/// sets the speed to Q12(1.6) along the way that the worm faces, and every update first takes
/// `TIMESTEP_SCALE_30_FPS(dt, Q12(0.5)) >> 2` off. The same sums in C give the speeds and the distances.
@Test func combatBloodsuckerPush() throws {
    // Harry looks along Z, 90° to the left of the way that the worm faces.
    var injury = PlayerInjury()
    injury.contact(24576, from: 0, attack: 69)
    let accepted = injury.receive(heading: 1024, changingGait: false)
    #expect(accepted && injury.momentum == .push(turn: 1024) && injury.animation?.clip.keys == 777...789)

    let street = try combatStreet(), step = CombatStep(vCount: 630)
    #expect(step.delta == 163)
    var player = TownPlayer(collision: street)
    player.place(at: .zero, facing: 0, collision: street)
    player.startInjury(momentum: injury.momentum, collision: street)

    let checks: [Int: (speed: Int, way: Int)] = [1: (5940, 236), 5: (3488, 935), 11: (0, 1261)]
    for tick in 1...11 {
        player.moveDuringInjury(step, momentum: injury.momentum, actors: [], collision: street)
        guard let check = checks[tick] else { continue }

        #expect(player.speed * 4096 == Float(check.speed), "\(tick)")
        #expect(player.position.x * 4096 == Float(check.way) && player.position.z == 0, "\(tick)")
    }
}

/// Player_ReceiveDamage 7085–7110. While Harry reacts, another bite of a Bloodsucker is free. Any other hit costs
/// health and takes his speed.
@Test func combatBloodsuckerRepeat() {
    var injury = PlayerInjury()
    injury.contact(4096, from: 0, attack: 69)
    _ = injury.receive(heading: 2048, changingGait: false)
    let health = injury.health
    injury.contact(4096, from: 1, attack: 69)
    let again = injury.receive(heading: 2048, changingGait: false)
    #expect(
        !again && injury.health == health && injury.pending == 0
            && injury.momentum == .push(turn: GroanerMovement.signed(2048)))

    injury.contact(4096, from: 0, attack: 40)
    _ = injury.receive(heading: 0, changingGait: false)
    #expect(injury.health < health && injury.momentum == .none)

    // A bite in another reaction neither hurts nor pushes, and a bite that kills does not push either.
    let rest = injury.health
    injury.contact(4096, from: 0, attack: 69)
    _ = injury.receive(heading: 0, changingGait: false)
    #expect(injury.health == rest && injury.momentum == .none)

    var last = PlayerInjury()
    last.contact(200 * 4096, from: 0, attack: 69)
    _ = last.receive(heading: 0, changingGait: false)
    #expect(last.dead && last.momentum == .none)
}

@Test(.needsDisc)
func combatHeadBank() throws {
    let disc = try TestDisc.library()
    let assets = try TestDisc.combatAssets()
    let opening = try disc.file("ANIM/HB_M0S00.ANM"), town = try disc.file("ANIM/HB_M2S00.ANM")
    let range = (125 * 156)..<(140 * 156)
    #expect(assets.mapBank[range] == town[range])
    #expect(assets.mapBank.prefix(range.lowerBound) == opening.prefix(range.lowerBound))
    #expect(assets.mapBank.dropFirst(range.upperBound) == opening.dropFirst(range.upperBound))
    // Independent Q8 composition of HB_BASE bones 1,3–6 and 1,7–10
    // with the signed bytes of HB_M2S00, y bias 255, chainsaw socket.
    let samples: [(Int, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
        (801, [-16, -372, 69], [-121, -340, 49], [-68, -397, 80]),
        (808, [60, -321, 119], [-79, -261, -18], [58, -318, 177]),
        (815, [59, -254, -2], [-58, -250, 13], [76, -200, -12]),
    ]
    for (key, right, left, exhaust) in samples {
        let pose = PoseSample(frame: key)
        let hands = assets.motorAnchors(
            .chainsaw, lower: PoseSample(frame: 0), upper: nil,
            action: pose, position: .zero, heading: 0, pitch: 0, yaw: 0)
        let q8 = SIMD3<Float>(256, -256, -256)
        #expect(hands.right * q8 == right && hands.left * q8 == left)
        #expect(hands.exhaust * q8 == exhaust)
        let mesh = assets[.chainsaw].vertices(
            hero: assets.hero, locomotion: pose, from: nil,
            blend: 1, upper: nil, weight: 0, pitch: 0, mapBank: assets.mapBank)
        #expect(!mesh.item.isEmpty && mesh.item.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    }
}

// attackReceived of the PAL source. PlayerLowerBodyState_DamageTorso*, DamageFeet* and DamagePush* (player_control.c
// 2395–2509) clear it on their last key, DamageHead (1982–2254) clears it on every update.
@Test func combatInjuryStaysUnanswered() {
    func struckUpdates(attack: Int) -> (struck: Int, reacting: Int) {
        var injury = PlayerInjury(location: .town)
        injury.contact(4096, from: 0, attack: attack)
        _ = injury.receive(heading: 2048, changingGait: false)
        var struck = 0, reacting = 0
        while injury.reacting {
            reacting += 1
            if injury.struck { struck += 1 }
            #expect(!injury.held)
            _ = injury.advance(delta: 164)
        }
        #expect(!injury.struck)
        return (struck, reacting)
    }

    for attack in [43, 53] {
        let run = struckUpdates(attack: attack)
        #expect(run.struck == run.reacting && run.reacting > 10, "Attack \(attack)")
    }
    for attack in [41, 42] {
        let run = struckUpdates(attack: attack)
        #expect(run.struck == 0 && run.reacting > 10, "Attack \(attack)")
    }
}

/// The turning horses trip Harry. He stumbles once, without a loss of health, and a dead Harry does not.
@Test func combatStumbleCostsNothing() {
    var injury = PlayerInjury()
    injury.stumble()
    #expect(!injury.reacting)

    injury.trip()
    injury.stumble()
    #expect(injury.reacting && injury.isUnhurt && injury.bank == .feet && injury.health == 409_600)
    #expect(!injury.isTripping)

    var dead = PlayerInjury()
    dead.contact(200 * 4096, from: 0)
    _ = dead.receive(heading: 0, changingGait: false)
    dead.trip()
    #expect(dead.dead && !dead.isTripping)
}
