import Foundation
import Testing
@testable import SH1Assets
@testable import SH1Game

/// What JACK is heard doing over ten seconds. Times are Q12 seconds.
///
/// Romper_Update with sharedFunc_800E60FC_2_s02, EUR romper.c 89–256, built
/// like the host reference of DamageReplay at ae9ba34, seed 1514. The hash
/// takes every request (cue, volume, pitch and JACK's position, or the stop)
/// and then control, clip, health, seed and the three timers of the update.
/// The sweep connects at once in a hold. Blood is left out with its draws.
private struct VoiceReplay {
    enum Start {
        case chase, jump, creep, crouch
    }

    /// The pitch in the hash for a request without one.
    private static let plain = 999

    static let cases = [
        Self(),
        Self(calm: false),
        Self(start: .jump, held: true, free: 20000),
        Self(start: .jump, held: true),
        Self(start: .jump, held: true, free: 24000, hits: [(9000, 60), (10500, 60), (16000, 60)]),
        Self(hits: [(1, 120), (2000, 60), (9000, 40)]),
        Self(hits: [(1, 270)]),
        Self(hits: [(1, 380), (14000, 1000)], aimed: 24000),
        Self(difficulty: .hard, hits: [(1, 300), (20000, 2000)]),
        Self(start: .creep, away: true),
        Self(start: .crouch, hits: [(12000, 10)], away: true),
        Self(difficulty: .easy, start: .jump, held: true, hits: [(8000, 2000)]),
        Self(start: .creep, walled: true),
    ]

    var difficulty = CombatDifficulty.normal
    var start = Start.chase
    var held = false
    var free = Int.max
    /// Harry is protected, so JACK never jumps.
    var calm = true
    var hits: [(at: Int, points: Int)] = []
    var aimed = 0
    /// Harry is out of sight and hearing.
    var away = false
    var walled = false

    func run(hz: Int, assets: RomperAssets) -> (check: UInt32, cues: Set<CombatCue>) {
        var random = CombatRandom()
        var health = RomperHealth(difficulty, random: &random)
        var jack = pose(assets)
        var voice = RomperVoice()
        var p = SIMD3(0, start == .jump ? -300 : 0, 0), phase = 0, next = 0
        var check: UInt32 = 0, cues: Set<CombatCue> = []
        let harry = SIMD3(0, 0, (start == .jump ? 3000 : 20000) + (away ? 400_000 : 0))
        let street = Street(walled: walled)

        func note(_ values: [Int]) {
            for v in values { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
        }
        func hear(_ sample: CombatSound.Sample, volume: Int, pitch: Int?) {
            if case .stop(let cue) = sample { return note([-cue.rawValue]) }
            note([sample.id, volume, pitch ?? Self.plain, p.x, p.y, p.z])
            if case .cue(let cue) = sample { cues.insert(cue) }
        }

        for tick in 0..<(hz * 10) {
            let now = tick * 4096 / hz, dt = ((tick + 1) * 4096) / hz - now
            phase += 25
            let poll = phase >= hz
            if poll { phase -= hz }
            while next < hits.count && now + 1 >= hits[next].at {
                health.hit(hits[next].points * 4096)
                next += 1
            }

            let view = RomperView(
                player: RomperTarget(point: harry), noise: 0, difficulty: difficulty,
                canLeap: !calm, step: CombatStep(delta: dt, control: poll ? 164 : 0))
            let struck = health.receive(&jack, player: [harry.x, harry.z], difficulty: difficulty)
            var drained = false
            switch jack.control {
            case .leap:
                guard let grab = jack.leap(from: p, to: view.player, delta: dt) else { break }
                if grab.audible { hear(.cue(.jackLeap), volume: 128, pitch: nil) }
                if held { jack.catchPlayer(from: p, player: view.player) { $0 } }
            case .recoil: jack.recoil(delta: dt, assets: assets)
            case .tumble: health.tumble(&jack, delta: dt, assets: assets, difficulty: difficulty, random: &random)
            case .retire: health.retire(&jack, at: p, targeted: now < aimed, random: &random) { _, _, _, _ in }
            case .pin: drained = jack.pin(at: p, holding: now < free, delta: dt, random: &random) != nil
            case .release: if poll { jack.release(random: &random) }
            default: jack.pursue(view, from: p, probe: street, assets: assets, random: &random) { walled }
            }

            let move = CombatMove(offset: jack.travel(delta: dt, gravity: (dt * 40141) >> 12), height: 0, material: 1)
            p = jack.integrate(at: p, move: move, playerHeight: 0, delta: dt)
            jack.animate(delta: dt, assets: assets)
            voice.update(
                delta: dt, clock: jack.clock, health: health.amount, struck: struck, drained: drained,
                random: &random, emit: hear)

            let status = jack.clock.motion.rawValue * 2 + (jack.clock.active ? 1 : 0)
            note([
                jack.control.rawValue, status, health.amount, Int(random.seed), voice.pain, voice.hold, voice.breath,
            ])
        }
        return (check, cues)
    }

    private func pose(_ assets: RomperAssets) -> RomperControl {
        var jack = RomperControl(yaw: 0, assets: assets)
        switch start {
        case .chase:
            jack.control = .chase
            jack.clock = RomperPlayback(.run, tracks: assets.tracks, key: 117)
            jack.speed = 5000
        case .jump:
            jack.control = .leap
            jack.clock = RomperPlayback(.leap, tracks: assets.tracks, key: 3)
            jack.speed = 6000
            jack.locked = true
            jack.cooldown = true
        case .creep:
            jack.control = .creep
            jack.clock = RomperPlayback(.creep, tracks: assets.tracks, key: 131)
            if !walled { jack.clock.link(.creep) }
            jack.speed = 0
        case .crouch:
            jack.control = .crouch
            jack.clock = RomperPlayback(.crouch, tracks: assets.tracks, key: 100)
            jack.speed = 0
        }
        return jack
    }
}

private struct Street: PursuitProbe {
    let walled: Bool

    func blocked(_ step: SIMD2<Int>) -> Bool { walled }
    func wall(before player: SIMD2<Int>) -> Bool { walled }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperVoice() throws {
    let assets = try RomperAssets(romperDisc())
    let expected: [Int: [UInt32]] = [
        25: [
            0xcdbcb5da, 0xa537677d, 0x8c99d88f, 0x01ca3206, 0x463ad354, 0xb0eaa1b0, 0x29b0967a, 0xf5e16ef1,
            0x7d3ab9f1, 0x5da283eb, 0xd56f18f4, 0x3feee091, 0xc76ba314,
        ],
        120: [
            0x1488220a, 0x090a6e91, 0xedaf8356, 0x2706edf8, 0xbf044be4, 0xa6e18034, 0xcf5e93f3, 0xf9453f50,
            0xce956650, 0x3c8d0cc0, 0x34637926, 0x37ca34d5, 0x11b48333,
        ],
    ]
    for hz in [25, 120] {
        let checks = try #require(expected[hz])
        var heard: Set<CombatCue> = []
        for (i, q) in VoiceReplay.cases.enumerated() {
            let result = q.run(hz: hz, assets: assets)
            #expect(result.check == checks[i], "Path \(i) at \(hz) Hz")
            heard.formUnion(result.cues)
        }
        #expect(heard == [.jackPain, .jackHold, .jackDrain, .jackLeap, .jackBreath, .jackStep])
    }
}

// Regression of the wiring. JACK cries before he lands, Harry answers each
// pulse of the drain on his next update and the growl ends with the hold.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperHoldSounds() throws {
    let disc = try romperDisc()
    var world = try World(map: disc.map(.opening, loadStory: false), combatAssets: CombatAssets(disc))
    world.reset(combatRules: CombatRules(opponents: .rompers))
    var heard: [CombatSound.Sample] = [], pulses: [Int] = [], answers: [Int] = [], cry: Int?, caught: Int?
    for tick in 0..<(120 * 12) {
        let held = world.combat?.injury.pin?.stage == .held && pulses.count >= 2
        world.advance(
            seconds: 1.0 / 120, controls: held && (tick / 12).isMultiple(of: 2) ? [.left] : [], running: false)
        let scene = try #require(world.combat)
        if caught == nil && scene.injury.pin != nil { caught = tick }
        for sound in scene.sounds {
            heard.append(sound.sample)
            switch sound.sample {
            case .cue(.jackLeap): cry = cry ?? tick
            case .cue(.jackDrain):
                pulses.append(tick)
                #expect((120...135).contains(sound.gain))
            case .cue(.wound):
                answers.append(tick)
                #expect(sound.gain == 32)
            default: break
            }
        }
        if heard.contains(.stop(.jackHold)) { break }
    }
    #expect(try #require(cry) <= (try #require(caught)))
    #expect(pulses.count >= 2 && answers == pulses.map { $0 + 1 })
    let growl = try #require(heard.firstIndex(of: .cue(.jackHold)))
    #expect(growl < (try #require(heard.firstIndex(of: .stop(.jackHold)))))
}
