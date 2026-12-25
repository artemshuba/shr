import Foundation
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

// The reference values come from the original C at decompilation revision ae9ba34, built for the host:
// sound/sd_call.c `Sd_SfxPlay`, `Sd_SfxWithPitchPlay`, `Sd_SfxAttributesUpdate` and `Sd_SfxStop`,
// chara/combat.c `Combat_GasWeaponSfxUpdate`, items/utils.c `Game_GasWeaponSfxUpdate`, the EUR
// g_Vab_InfoTable and libsd, with a separate model of the sound chip and the reverb at depth 20.
// BASE.VAB, MAP200.VAB and in turn PISTOL.VAB, DRILL.VAB and SAW.VAB. 511 sounds ask for a voice in
// 30 seconds, and 15 of them get none. Frames last 1764 samples at 25 Hz.
@Test(.needsDisc)
func combatMatchesTheOriginalPlayer() throws {
    let expected = [
        [283_258_281, 381_934_732], [239_465_930, 322_603_825], [287_430_575, 379_416_122],
        [240_565_758, 323_552_981], [337_728_579, 356_437_843], [263_464_795, 326_203_844],
        [286_038_010, 387_174_092], [199_330_969, 267_251_725], [163_017_240, 190_356_950],
        [176_433_236, 237_268_350], [70_087_340, 139_938_670], [108_949_781, 165_779_852],
        [135_325_272, 195_269_006], [139_233_263, 196_893_671], [124_234_290, 176_460_891],
    ]
    var chip = SoundChip(.silentCrashSite), script = CombatScript(assets: try TestDisc.combatAssets())
    var sums = [[Int]]()
    for frame in 0..<30 * CombatScript.frameRate {
        if frame.isMultiple(of: 2 * CombatScript.frameRate) { sums.append([0, 0]) }
        script.play(frame, on: &chip)
        for _ in 0..<SoundChip.sampleRate / CombatScript.frameRate {
            let sample = chip.next()
            sums[sums.count - 1][0] += abs(sample.left)
            sums[sums.count - 1][1] += abs(sample.right)
        }
    }
    #expect(sums == expected)
}

// Bit 2 of the mode, from an independent read of every bank.
@Test(.needsDisc)
func combatSoundsAskForReverb() throws {
    let assets = try TestDisc.combatAssets()
    let dry = assets.cues.filter { !$0.value.tone.hasReverb }.keys
    #expect(Set(dry) == [.grass, .floor4, .floor9, .nightCry, .hallStep, .mothCry])
    for weapon in Weapon.allCases {
        let item = assets[weapon]
        for effect in [item.attack, item.reload, item.empty, item.impact, item.starter].compactMap({ $0 }) {
            #expect(effect.tone.hasReverb && effect.left == 15_876 && effect.right == 15_876, "\(weapon)")
        }
    }
    // The volumes of the bank, the program and the tone, for the program and the note in sd_dat.c.
    let quieter: [Int: Set<CombatCue>] = [
        0: [.nightCry], 7500: [.step], 8751: [.chase, .leap], 12_501: [.growl, .hurt],
        13_751: [.bugBite, .bugHurt, .bugChirp, .bugCall],
        6875: [
            .concrete, .grass, .floor4, .stumble, .finish, .floor9, .stumbleMetal, .stalkerNotice, .stalkerAttack,
            .stalkerHurt, .stalkerGrab, .mumblerNotice, .mumblerAttack, .mumblerHurt, .mumblerGrab, .gasp,
        ],
    ]
    for (cue, effect) in assets.cues {
        let expected = quieter.first { $0.value.contains(cue) }?.key ?? 15_876
        #expect(effect.left == expected && effect.right == expected, "\(cue)")
    }
}

// Tones that repeat, with the block that follows the last one. The start of a motor plays once.
@Test(.needsDisc)
func combatMotorsRepeatTheirEnd() throws {
    let assets = try TestDisc.combatAssets()
    let saw = assets[.chainsaw], drill = assets[.drill]
    let motors = [saw.attack, saw.impact, drill.starter, drill.attack, drill.impact].map(\.?.sample)
    #expect(motors.map { $0?.blockCount } == [682, 794, 555, 184, 794])
    #expect(motors.map { $0?.loopBlock } == [463, 2, 507, 1, 2])
    let loops = assets.cues.compactMapValues(\.sample.loopBlock)
    #expect(
        loops == [
            .wormHum: 4, .wormGurgle: 6, .splitKill: 700, .feelerBurrow: 338, .feelerCrawl: 2, .carousel: 348,
            .repulse: 479, .groundFire: 323, .tremor: 7, .tremorEcho: 7, .lastTremor: 7, .lastTremorEcho: 7,
        ])
}

@Test(.needsDisc)
func combatStopSilencesTheMotor() throws {
    let assets = try TestDisc.combatAssets()
    var chip = SoundChip(.silentCrashSite), player = CombatSoundPlayer(), gas = GasWeapon()
    func isHeard(seconds: Double) -> Bool {
        (0..<Int(seconds * Double(SoundChip.sampleRate))).reduce(false) { heard, _ in chip.next().left != 0 || heard }
    }
    gas.start(.chainsaw)
    let voices = gas.voices(.chainsaw, player: .zero, camera: CombatScript.camera)
    player.run(voices, weapon: .chainsaw, assets: assets, on: &chip)
    #expect(isHeard(seconds: 5) && isHeard(seconds: 0.1))

    player.stop(on: &chip)
    _ = isHeard(seconds: 2)
    #expect(!isHeard(seconds: 0.5))
}

// Bloodsucker_Update calls SD_Call once, sets the level on every update and ends with Sd_SfxStop.
@Test(.needsDisc)
func combatLastingSoundFollowsItsLevel() throws {
    let assets = try TestDisc.combatAssets()
    var chip = SoundChip(.silentCrashSite), player = CombatSoundPlayer()
    /// The mean level of a second in which the sounds are set 25 times.
    func level(_ loops: [CombatLoop]) -> Int {
        var sum = 0
        for _ in 0..<CombatScript.frameRate {
            player.sustain(loops, assets: assets, on: &chip)
            for _ in 0..<SoundChip.sampleRate / CombatScript.frameRate { sum += abs(chip.next().left) }
        }
        return sum / SoundChip.sampleRate
    }
    func hum(_ attenuation: Int) -> [CombatLoop] {
        [CombatLoop(cue: .wormHum, mix: CombatMix(attenuation: attenuation))]
    }

    // The sample alone lasts 2.35 seconds.
    let loud = (0..<4).map { _ in level(hum(0)) }
    #expect(loud.allSatisfy { $0 > 100 })

    _ = level(hum(192))
    let quiet = level(hum(192))
    #expect(quiet > 10 && quiet < loud[3] / 2)

    // It keeps its voice while it is silent and comes back by its level alone.
    _ = level(hum(255))
    #expect(level(hum(255)) <= 1 && level(hum(0)) > 100)

    _ = level([])
    _ = level([])
    #expect(level([]) <= 1)
    #expect(level(hum(0)) > 100)

    // The echo needs a moment to fade. Its integers round down and can settle at -1.
    player.stop(on: &chip)
    for _ in 0..<2 * SoundChip.sampleRate { _ = chip.next() }
    #expect((0..<SoundChip.sampleRate).allSatisfy { _ in abs(chip.next().left) <= 1 })
}

/// The calls of the reference run.
private struct CombatScript {
    static let frameRate = 25
    static let camera = CameraPose(position: [0, 0, 2], yaw: 0, pitch: 0)
    /// Q12 seconds of a frame.
    private static let delta = 164
    /// The volume and the balance that `combatMixerInputs` checks for each place.
    private static let ahead = SIMD3<Float>(3, 0, -2), left = SIMD3<Float>(-12, 0, -3)
    private static let right = SIMD3<Float>(6.125, 0, 0)

    let assets: CombatAssets
    private var player = CombatSoundPlayer()
    private var gas = GasWeapon()
    private var tool: Weapon?

    init(assets: CombatAssets) {
        self.assets = assets
    }

    mutating func play(_ frame: Int, on chip: inout SoundChip) {
        runMotor(frame)
        let weapon = tool ?? .handgun
        let voices = gas.voices(weapon, player: .zero, camera: Self.camera)
        player.run(voices, weapon: weapon, assets: assets, on: &chip)
        player.play(guns(frame) + steps(frame) + enemies(frame), assets: assets, on: &chip)
    }

    /// The drill starts, runs, meets something every 1.2 seconds and runs out of power. Then the saw starts.
    private mutating func runMotor(_ frame: Int) {
        switch frame {
        case 375, 560:
            tool = frame == 375 ? .drill : .chainsaw
            gas = GasWeapon()
        case 380, 565:
            if let tool { gas.start(tool) }
        case 381...:
            guard let tool, frame > 565 || frame < 560 else { return }

            // Both attacks of a tap keep the motor going. No other one winds it down.
            if frame == 500 { gas.advance(60 * 4096, weapon: tool, attackID: 0) }
            gas.advance(Self.delta, weapon: tool, attackID: 2)
            if frame == 392 { gas.finishStart() }
            if frame % 30 < 4 { gas.touch() }
        default: break
        }
    }

    private func guns(_ frame: Int) -> [CombatSound] {
        guard frame < 375 else { return [] }

        return [
            frame % 20 == 3 ? sound(.attack(.handgun)) : nil,
            frame % 20 == 4 ? sound(.impact(.handgun), at: Self.right) : nil,
            frame % 60 == 40 ? sound(.reload(.handgun)) : nil,
            frame % 60 == 50 ? sound(.empty(.handgun)) : nil,
        ].compactMap { $0 }
    }

    private func steps(_ frame: Int) -> [CombatSound] {
        let floors: [CombatCue] = [.concrete, .grass, .floor4, .floor8, .floor9, .metal]
        return [
            frame % 8 == 0
                ? sound(.cue(floors[frame / 8 % floors.count]), volume: 64, pitch: frame * 5 % 64 - 32) : nil,
            frame % 6 == 1 ? sound(.cue(.step), at: Self.ahead, volume: 64, pitch: frame * 7 % 64 - 10) : nil,
        ].compactMap { $0 }
    }

    private func enemies(_ frame: Int) -> [CombatSound] {
        let bird: [CombatCue] = [
            .airCry, .airPain, .airCall, .airAttack, .airDeath, .airHoverWing, .airGlideWing, .airTransition,
        ]
        return [
            frame % 15 == 2 ? sound(.cue(.growl), at: Self.left) : nil,
            frame % 12 == 5 ? sound(.stop(.growl)) : nil,
            frame % 40 == 10 ? sound(.cue(.bite), volume: 32) : nil,
            frame % 9 == 7 ? sound(.cue(bird[frame / 9 % bird.count]), at: Self.right) : nil,
            frame % 50 == 20 ? sound(.stop(.airCry)) : nil,
            frame % 25 == 11 ? sound(.cue(.chase), volume: 0) : nil,
            (200..<260).contains(frame) ? sound(.cue(.leap), at: Self.left) : nil,
        ].compactMap { $0 }
    }

    private func sound(
        _ sample: CombatSound.Sample, at position: SIMD3<Float> = .zero, volume: Int = 128, pitch: Int? = nil
    ) -> CombatSound {
        CombatSound(sample, at: position, volume: volume, pitch: pitch, player: .zero, camera: Self.camera)
    }
}
