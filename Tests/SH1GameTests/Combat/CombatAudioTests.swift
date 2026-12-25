import Foundation
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// ae9ba34 EUR sharedFunc_800E71E8_2_s00 isolated with main/rng.c, seed
// 1514. Positions unused. Sfx calls recorded before attenuation. Full
// speed Q12(3.6), field_114 = 4096. Timers below are Q12 seconds.
@Test func combatVoiceRequests() {
    var voice = GroanerVoice()
    var random = CombatRandom()
    func check(
        _ dt: Int, _ key: Int, _ motion: GroanerVoice.Motion, _ request: GroanerVoice.Request?,
        _ timer: Int, _ cues: [[Int]], health: Int = 210, prone: Bool = false
    ) {
        var requests: [[Int]] = []
        voice.update(
            delta: dt, request: request, motion: motion, health: health * 4096, prone: prone,
            key: key, speed: 14745, limit: 14745, random: &random
        ) { cue, gain, pitch in
            requests.append([cue.rawValue, gain] + (pitch.map { [$0] } ?? []))
        }
        #expect(voice.timer == timer)
        #expect(requests == cues)
    }
    check(164, 363, .running, nil, 2425, [[1410, 64]])
    check(164, 368, .running, nil, 2261, [[1413, 128, 34], [1413, 128, 34]])
    check(164, 369, .running, nil, 2097, [])
    check(164, 370, .running, nil, 1933, [])
    check(164, 375, .running, nil, 1769, [[1413, 128, 33]])
    check(164, 391, .running, nil, 1605, [[1413, 128, 38]])
    check(164, 214, .jumping, .jump, -1228, [])
    check(1227, 221, .jumping, nil, -1, [])
    // Groaner_Update skips the voice routine entirely on a frozen update.
    check(0, 222, .jumping, nil, -1, [])
    voice.firstFall = true
    check(1, 222, .jumping, .hit, 4096, [[1411, 128], [1414, 128]], prone: true)
    check(1, 223, .jumping, .hit, 4095, [], prone: true)
    check(4094, 94, .other, .hit, 1, [], prone: true)
    check(1, 95, .other, .hit, 4096, [[1409, 128]], prone: true)
    check(4096, 96, .other, .hit, 4096, [[1414, 128]], health: 0, prone: true)
    check(4096, 363, .running, nil, 2272, [[1410, 64]])
    #expect(random.rand16() == 19110)

    // Start the negative timer, then enter both paw windows on its
    // expiry. The voice precedes both paws. No repeat at the same key.
    voice = GroanerVoice()
    random = CombatRandom()
    check(164, 214, .jumping, .jump, -1228, [])
    check(1228, 368, .running, nil, 8192, [[1411, 128], [1413, 128, 34], [1413, 128, 34]])
    check(164, 368, .running, nil, 8028, [])
}

// ae9ba34 EUR sfx.c 14–149, Vc_StereoBalanceGet and Sd_SfxWithPitchPlay
// isolated with truncating sqrt / VectorNormal, cardinal view matrices,
// Q7 global 128 and volumeSe 127. nil pitch follows Sd_SfxPlay (fine 0).
// Check integer inputs to the mixer separately from VAB PCM and host pan.
@Test func combatMixerInputs() {
    var camera = CameraPose(position: [0, 0, 2], yaw: 0, pitch: 0)
    func check(
        _ cue: CombatSound.Sample, _ position: SIMD3<Float>, _ volume: Int, _ pitch: Int?,
        _ expected: [Int]
    ) {
        let v = CombatSound(cue, at: position, volume: volume, pitch: pitch, player: .zero, camera: camera).mix
        #expect([v.volume, v.balance, v.left, v.right, v.fine] == expected)
    }
    check(.attack(.handgun), .zero, 128, nil, [255, 0, 127, 127, 0])
    check(.cue(.bite), .zero, 32, nil, [64, 0, 32, 32, 0])
    check(.cue(.step), [1, 0, 2], 128, 37, [245, 127, 1, 94, 186])
    check(.cue(.step), [-1, 0, 2], 128, 37, [245, -127, 94, 1, 186])
    check(.cue(.step), [3, 0, -2], 64, -7, [96, 76, 16, 37, 92])
    check(.cue(.leap), [-12, 0, -3], 128, nil, [42, -119, 21, 2, 0])
    check(.cue(.leap), [6.125, 0, 0], 128, nil, [126, 121, 4, 63, 0])
    check(.cue(.leap), [10, 0, 0], 128, nil, [64, 125, 1, 32, 0])
    check(.cue(.step), [10, 3, -4], 128, 0, [52, 106, 4, 20, 127])
    camera.position.z = 12.5
    check(.cue(.leap), [10, 0, 0], 128, nil, [32, 79, 7, 16, 0])
    camera.yaw = .pi / 2
    check(.impact(.pipe), [0, 0, -2], 192, nil, [192, -127, 58, 1, 0])
    check(.impact(.pipe), [0, 0, -64], 192, nil, [0, -127, 0, 0, 0])
    let mono = CombatMix(
        source: [0, 0, -2], volume: 192, pitch: nil, trim: -50, player: .zero,
        camera: camera, mono: true)
    #expect(mono.left == 58 && mono.right == 58 && mono.balance == 0)
}

// ae9ba34 EUR game_main.c 129–135, 287–295. Synthetic horizontal
// counts in range, cap at 1052. g_DeltaTime zero freezes the controller.
// Player_Update -> Player_CombatUpdate -> Groaner_Update. For the arena
// fixture, begin the windup on update 2. Isolated EUR Anim_BlendLinear
// and Anim_PlayOnce yield 346 on update 3, 362 on 18, 214 on 21,
// then 222 on 38. Start the handgun on update 16. The locked
// raise reaches 592 on 36, then links to 594 on 38. On positive update 39 both
// actors see their incoming active keys (594 and 222).
@Test func combatUpdateOrder() {
    let a = CombatStep(vCount: 317), b = CombatStep(vCount: 634)
    let cap = CombatStep(vCount: 2048)
    #expect(a.delta == 82 && b.delta == 164 && cap.delta == 273)
    #expect(a.gravity * 4096 == 806 && b.gravity * 4096 == 1612 && cap.gravity * 4096 == 2675)

    for hz in [30, 60, 120] {
        var clock = SimulationClock(hz: 120)
        var f = RangeFixture(distance: 0.55)
        var frameCues: [Int] = []
        var tick = 0
        // Display cadence only groups the supplied updates. This is not
        // a measurement of the console's wall clock or its frame rate.
        for _ in 0..<(44 / (120 / hz)) {
            f.scene.clearSounds()
            for _ in 0..<clock.steps(for: 1 / Double(hz)) {
                tick += 1
                let before = f.scene.sounds.count
                if tick == 16 { f.tap(.attack) }
                let step: CombatStep = [39, 41].contains(tick) ? CombatStep(vCount: 0) : tick == 42 ? b : a
                f.scene.tick(step, player: &f.player, controls: [], running: false, collision: f.collision)
                let cues = f.scene.sounds.dropFirst(before).map { $0.sample.id }
                let dog = f.scene.dogs[0]
                switch tick {
                case 1: #expect(dog.phase == .chase)
                case 2: #expect(dog.phase == .windup && dog.hasDetectedPlayer)
                case 15: #expect(f.scene.phase == .lowered)
                case 16: #expect(f.scene.phase == .raising && f.scene.upper.frame == 506)
                case 17: #expect(f.scene.upper.frame == 570)
                case 18: #expect(dog.phase == .leap && dog.sample.frame == 362)
                case 21: #expect(dog.phase == .leap && dog.sample.frame == 214)
                case 34: #expect(cues == [1411])
                case 37: #expect(dog.sample.frame == 221 && f.scene.phase == .priming)
                case 38, 39:
                    #expect(dog.sample.frame == 222 && f.scene.upper.frame == 594)
                    #expect(
                        f.scene.injury.pending == 0 && f.scene.status.rounds == 15 && cues == (tick == 38 ? [1406] : [])
                    )
                case 40, 41:
                    // Damage rolls 276 and 305 bracket blood emission.
                    #expect(f.scene.status.rounds == 14 && f.scene.noise == 200)
                    #expect(dog.healthQ12 == 210 * 4096 - 439700 && dog.phase == .leap)
                    #expect(f.scene.injury.pending == 36810 && f.scene.hp == 100)
                    #expect(cues == (tick == 40 ? [1283, 1286, 1414] : []))
                case 42, 43:
                    #expect(f.scene.injury.health == 409600 - 2 * 36810 && f.scene.injury.pending == 0)
                    #expect(f.scene.phase == .lowered && f.scene.status.rounds == 14)
                    #expect(f.scene.noise == (tick == 42 ? 32 : 16))
                    #expect(f.scene.injury.animation?.blend == (tick == 42 ? 1640 : 2460))
                    #expect(cues == (tick == 42 ? [1327] : []))
                default: break
                }
            }
            frameCues += f.scene.sounds.map { $0.sample.id }
        }
        #expect(tick == 44)
        #expect(Array(frameCues.suffix(4)) == [1283, 1286, 1414, 1327])
    }
}

// SLES-01514. `SdVoKeyOn` picks the tone by the note in sd_dat.c and ignores the tone index
// there, which differs for 1380, 1381 and 1383. Independently enumerated samples, accumulated signed samples after integer ADPCM filtering
// through the first end flag. Counts, totals and rates, no bank data.
@Test(.needsDisc)
func combatPCM() throws {
    let assets = try TestDisc.combatAssets()
    func check(_ effect: SoundEffect?, _ count: Int, _ sum: Int, _ rate: Int, fine: Int = 0) throws {
        let effect = try #require(effect), sample = effect.sample
        var history = VoiceSample.History(), total = 0
        var block = [Int32](repeating: 0, count: VoiceSample.samplesPerBlock)
        for index in 0..<sample.blockCount {
            sample.decode(block: index, history: &history, into: &block, at: 0)
            total += block.reduce(0) { $0 + Int($1) }
        }
        #expect(sample.blockCount * VoiceSample.samplesPerBlock == count && total == sum)

        // The SPU plays at most four times faster than 44.1 kHz.
        let pitch = min(0x3fff, MusicVoice.pitch(fine: effect.note * 128 + fine, tone: effect.tone))
        #expect((44100 * pitch + 2048) / 4096 == rate)
    }
    let cues: [(CombatCue, Int, Int, Int)] = [
        (.growl, 12208, -147166, 10993), (.hurt, 9800, 148028, 10993), (.chase, 3108, 31017, 9421),
        (.leap, 11452, -193940, 13103), (.step, 1792, -338890, 16010), (.fall, 12012, -368387, 11316),
        (.collapse, 4844, -947, 11671), (.ground, 5544, 497557, 11671), (.breath, 14000, -15088, 11671),
        (.bite, 2800, 22028, 11671), (.beak, 3472, 6250, 11671),
        (.airCry, 16968, 60646, 8990), (.airPain, 5376, 122939, 8990), (.airCall, 4648, -23736, 8990),
        (.airAttack, 7812, 24809, 8990), (.airDeath, 7812, 24809, 24742), (.airHoverWing, 6356, 22636, 8990),
        (.airGlideWing, 6356, 22636, 23353), (.airTransition, 3052, -6596, 11337),
        (.concrete, 1540, 1983, 7989), (.finish, 4228, -412597, 11639),
        (.grass, 3556, 258364, 9948), (.floor4, 5908, -65245, 10993), (.stumble, 4564, -10261, 19068),
        (.floor9, 3304, 25602, 8398), (.stumbleMetal, 4508, 3929, 15127),
        (.floor8, 4760, 18656, 26895), (.metal, 1596, -283, 8000),
        (.bugBite, 3612, -10322, 8990), (.bugHurt, 6076, 485950, 8990),
        (.bugChirp, 4256, 43733, 8990), (.bugCall, 4144, 76772, 8990),
        (.clawStep, 10276, 132864, 14976), (.clawGround, 15092, -2288762, 12586),
        (.clawHurt, 12404, 60199, 17808), (.clawLanding, 16716, -176791, 16807),
        (.clawSplash, 16268, -574225, 15708), (.clawCall, 52472, 576512, 16441),
        (.clawOverhead, 19852, 554686, 16516),
        // PAL SND/MAP201.VAB sector 26801, program 2, and BASE.VAB tone 9.
        // Counts and sums from a separate decoder, rates from PitchTbl.
        (.wound, 4424, -33346, 11671), (.jackPain, 11872, 143656, 13889), (.jackHold, 23352, 96795, 7364),
        (.jackDrain, 10864, -343112, 15601), (.jackLeap, 5964, -30805, 11025), (.jackBreath, 10808, -132085, 9830),
        (.jackStep, 4508, 129610, 11682),
        // PAL SND/MAP702.VAB sector 28385, program 3, which MAP7_S02 loads.
        (.stalkerNotice, 7588, 58118, 4231), (.stalkerAttack, 7448, -65388, 9378), (.stalkerHurt, 6524, -40623, 11230),
        (.stalkerGrab, 7504, -220148, 9518),
        // PAL SND/MAP100.VAB sector 26179, program 3. MAP101…103, 603 and 604 hold the same samples.
        (.mumblerNotice, 16604, 1302135, 8979), (.mumblerAttack, 6496, 508462, 13340),
        (.mumblerHurt, 6076, 144424, 11897), (.mumblerGrab, 17500, -687613, 10680),
        // Program 4 of the same bank. MAP101 and MAP604 hold the same sample.
        (.larvalFright, 4816, -59473, 33926),
        // PAL SND/MAP402.VAB sector 27487, program 2. MAP600 holds the same samples. The outdoor bird never asks
        // for the first one, whose note lies above the highest pitch of the SPU, 0x3fff.
        (.nightCry, 7252, 30434, 176389), (.nightPain, 7252, 30434, 14707), (.nightCall, 4480, -15922, 11994),
        (.nightAttack, 7084, -14529, 14255), (.nightDeath, 5180, -128159, 13103),
        (.nightHoverWing, 11004, 188421, 12371), (.nightGlideWing, 11004, 188421, 23353),
        (.nightTransition, 3052, -6596, 9819),
        // PAL SND/MAP303.VAB sector 27095, program 3. MAP304 has the same tones.
        (.nurseTriumph, 9828, -114460, 12780), (.nurseMoan, 15008, 443660, 14352), (.nurseGroan, 11284, 90135, 14352),
        (.nurseCut, 5768, 4793, 9895), (.nurseBruise, 7448, -265865, 10476), (.nurseShot, 7196, -188252, 10476),
        (.puppetDrag, 5012, 62709, 10993), (.doctorTriumph, 9828, -114460, 12780),
        (.doctorMoan, 27412, -270828, 10142), (.doctorGroan, 19740, -539221, 10142),
        (.doctorCut, 9828, -121249, 14395), (.doctorBruise, 8596, -110514, 16161),
        (.doctorShot, 9828, -121249, 12123), (.puppetStep, 3108, 122561, 12123),
        // Program 0 of the same bank. Both repeat, from blocks 4 and 6 on.
        (.wormHum, 25060, 10106, 10670), (.wormGurgle, 31528, 20935, 11057),
        // PAL SND/MAP105.VAB sector 26551, program 0. The jaws that close repeat from block 700 on.
        (.splitCall, 19572, -2188896, 8398), (.splitGrunt, 3500, -68407, 7063),
        (.splitHeadbutt, 15428, -1784613, 14976), (.splitStep, 4452, -3232, 8904), (.splitKill, 44100, 124380, 10584),
        (.splitBite, 22120, -174990, 11219), (.droolDrop, 6384, -373828, 6665), (.splitRoar, 28448, -498038, 9421),
        (.splitDeath, 52444, -2648972, 7063),
        // PAL SND/MAP403.VAB program 0, and tone 9 of BASE.VAB. The burrow repeats from block 338 on, the crawl from 2.
        (.hallStep, 4676, 23664, 8484), (.feelerCry, 19376, 64604, 9895), (.feelerBurrow, 27692, 45930, 12080),
        (.feelerAcid, 6328, 51937, 5233), (.feelerRise, 25564, -1708056, 9873), (.feelerCrawl, 11004, -28534, 6708),
        (.burn, 5152, 13599, 11671),
        // PAL SND/MAP405.VAB program 1.
        (.mothCry, 13860, -6_837_278, 13264), (.mothHurt, 9324, -293211, 9938), (.mothSting, 7700, -386345, 13264),
        (.mothSpit, 9940, -89496, 11154), (.mothDeath, 30828, -258000, 8850),
        // PAL SND/MAP604.VAB programs 0 and 1. The motor repeats from block 348 on.
        (.carousel, 29120, -262441, 10680), (.cybilRide, 13944, 196578, 7063), (.pistolCock, 6048, 27476, 13910),
        (.pistolDrop, 15036, 69203, 19671), (.cybilShot, 9436, 102002, 11025), (.cybilStrike, 6916, -24127, 14384),
        // PAL SND/MAP703.VAB programs 0 to 2. Two tones of program 1 answer to the same note, and both repeat.
        (.repulse, 15428, -72849, 13835), (.thunderClap, 23716, 67228, 8581), (.thunderRoll, 23716, 67228, 18540),
        (.boltStrike, 24024, 719427, 13372), (.boltHit, 24024, 719427, 48590), (.groundFire, 12404, 407222, 8258),
        (.incubusDeath, 16744, -209048, 16602), (.wingBeat, 15428, -6_018_740, 9873), (.emberBurst, 19292, 32794, 4910),
        (.tremor, 29624, -65183, 9884), (.tremorEcho, 29624, -65183, 13189), (.lastTremor, 29624, -65183, 9884),
        (.lastTremorEcho, 29624, -65183, 13189),
    ]
    for (cue, count, sum, rate) in cues {
        try check(assets.cues[cue], count, sum, rate)
    }
    try check(assets.cues[.step], 1792, -338890, 17410, fine: 186)
    try check(assets[.chainsaw].attack, 19096, -58368, 13458)
    try check(assets[.drill].starter, 15540, -4989, 14492)
    // DRILL tone 2 repeats at block 1, after 28 zero samples.
    try check(assets[.drill].attack, 5152, -2512, 13491)
    for w in [Weapon.chainsaw, .drill] {
        try check(assets[w].impact, 22232, 68873, 22416)
    }
    try check(assets[.blaster].attack, 30212, -2555188, 33969)
    try check(assets[.handgun].attack, 9800, -218817, 15127)
    try check(assets[.handgun].impact, 6776, -13145, 11897)
    try check(assets[.shotgun].attack, 16688, -78133, 25452)
    try check(assets[.shotgun].impact, 6776, -13145, 17991)
    // PAL SND/RIFEL.VAB sector 29350, program 0. Tones 0...3
    // reference samples 4, 1, 2 and 3. Notes 48...51 in sd_dat.c.
    try check(assets[.rifle].attack, 17864, 70539, 14277)
    try check(assets[.rifle].reload, 9492, 81239, 20198)
    try check(assets[.rifle].empty, 7868, 30857, 20198)
    try check(assets[.rifle].impact, 6776, -13145, 15127)
    try check(assets[.pipe].attack, 3528, 33916, 8473)
    try check(assets[.pipe].impact, 6944, -181532, 13889)
    // PAL SND/FUEL.VAB program 0, notes 48–53, tones 0–5.
    try check(assets[.knife].attack, 1988, -18308, 10993)
    try check(assets[.knife].impact, 7784, 703872, 14147)
    try check(assets[.hammer].attack, 3528, 33916, 8473)
    try check(assets[.hammer].impact, 6944, -181532, 13889)
    try check(assets[.axe].attack, 4900, 978431, 11230)
    try check(assets[.axe].impact, 6944, -181532, 13889)
    try check(assets[.katana].attack, 8036, 147790, 13867)
    try check(assets[.katana].impact, 7784, 703872, 14147)
}

// ae9ba34 EUR. Record only the deterministic calls in a practice room
// with fixed stats, no weather and FloorType_Default. Each fragment
// starts with the same seed. The two patrol distances always take both
// short-circuit tests. Use the original voice timers, shot and blood
// loops, and an independent 64-bit calculation for the raw samples.
@Test func combatRandomOrder() throws {
    for distance: Float in [25, 2, 0.55] {
        let miss = distance == 25, shotgun = distance == 2, bite = distance < 1
        let last = miss ? 96 : shotgun ? 51 : 39
        let health = shotgun ? 600 : 210
        var f = RangeFixture(distance: distance, health: health, random: CombatRandom(recording: true))
        if shotgun { f.tap(.select(.shotgun)) }
        if !bite { f.tap(.attack) }
        var expected = [CombatRandom.Draw]()
        var seed = 1514
        func roll(_ caller: CombatRandom.Caller, _ count: Int = 1, dog: Int? = nil) {
            for _ in 0..<count {
                seed = (1664525 * seed + 1013904223) % 4294967296
                expected.append(.init(actor: dog, caller: caller, value: seed / 131072))
            }
        }

        for t in 1...last {
            if bite {
                if t == 16 { f.tap(.attack) }
                f.scene.tick(
                    CombatStep(vCount: 317), player: &f.player, controls: [], running: false, collision: f.collision)
            } else {
                f.advance(1)
            }
            roll(.footsteps, 2)
            if t == last {
                roll(.flash, 2)
                roll(.smokeSpawn, shotgun ? 22 : 12)
                if shotgun {
                    // Combat_AttackUpdate 579–592 and Ray_TraceSetup,
                    // func_8006EEB8, Combat_HitApply, func_8005F6B0.
                    // Yaw 2048, pitch 959. Floor type 0 rejects each
                    // drop after the three position draws.
                    for pellet in 0..<12 {
                        roll(.radius)
                        roll(.angle)
                        if [0, 2, 3, 4, 8, 9, 11].contains(pellet) {
                            roll(.damage)
                            roll(.blood, 14)
                            roll(.drop, 3)
                        }
                    }
                } else {
                    roll(.spread)
                    roll(.radius)
                    roll(.angle)
                    if !miss {
                        roll(.damage)
                        roll(.blood, 22)
                        roll(.drop, 6)
                    }
                }
            }

            // Groaner_ControlRunForward, WalkForward and
            // sharedFunc_800E71E8. Raw vCount advances AI on each
            // positive update. Native AI polls at 25 Hz and on entry.
            for dog in 0...1 {
                let far = dog == 1 || miss
                if t == 1 { roll(.voice, dog: dog) }
                if t == 2 {
                    roll(.steering, far ? 16 : 1, dog: dog)
                    if !far && shotgun { roll(.decision, dog: dog) }
                }
                if far && t >= 3 && (t == 3 || bite || t * 25 / 120 != (t - 1) * 25 / 120) {
                    roll(.patrol, 2, dog: dog)
                }
                if bite && dog == 0 && t == last {
                    roll(.damage, dog: 0)
                    roll(.blood, 14, dog: 0)
                    roll(.drop, 3, dog: 0)
                }
                if bite && dog == 1 && (27...38).contains(t) { roll(.voice, t == 38 ? 2 : 1, dog: 1) }
                if miss && dog == 1 && (63...72).contains(t) { roll(.voice, t == 72 ? 2 : 1, dog: 1) }
                if miss && dog == 0 && (67...85).contains(t) { roll(.voice, t == 85 ? 2 : 1, dog: 0) }
                roll(.pitch, dog: dog)
            }
            if t == last { roll(.smokeUpdate, shotgun ? 5 : 3) }
            try #require(f.scene.random.draws?.count == expected.count, "distance \(distance), update \(t)")
        }

        let draws = try #require(f.scene.random.draws)
        if let n = draws.indices.first(where: { draws[$0] != expected[$0] }) {
            Issue.record("distance \(distance), draw \(n + 1) expected \(expected[n]), got \(draws[n])")
        }
        #expect(draws.count == (miss ? 553 : shotgun ? 425 : 329))
        #expect(f.scene.random.seed == UInt32(seed))
        #expect(f.scene.target == (miss ? nil : 0))
        #expect(f.scene.dogs.map(\.phase) == [miss ? .patrol : .leap, .patrol])
        #expect(f.scene.dogs[0].healthQ12 == health * 4096 - (miss ? 0 : shotgun ? 1443750 : 439700))
        #expect(f.scene.dogs[1].healthQ12 == health * 4096)
        #expect(f.scene.injury.pending == (bite ? 36810 : 0))
        if miss { #expect(f.scene.effects.sprites.allSatisfy { $0.smoke }) }
        if bite {
            f.scene.tick(
                CombatStep(vCount: 634), player: &f.player, controls: [], running: false, collision: f.collision)
            #expect(f.scene.injury.health == 335980)
        }
    }
}
