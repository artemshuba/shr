import Foundation
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

// Expected values come from a host build of the original C at ae9ba34, EUR. Groaner_Init and
// sharedFunc_800E384C_2_s00 of groaner.c, func_80070360, func_8006FD90 (collision/los.c), AirScreamer_Init and
// sharedFunc_800DC200, 800DC438 and 800DC598 of air_screamer.c, built as MAP2_S00 and as each of the
// other four maps, whose output is identical. The sight table is the one the disc test below reads.
// Stubbed: the ray, which hits no character, and the launch probe, both with a given answer, a flat floor of
// type 1 and no ceilings.

struct Checksum {
    private(set) var value: UInt32 = 0

    mutating func mix(_ number: Int) { value = value &* 31 &+ UInt32(truncatingIfNeeded: number) }
}

/// Groaner_Init with 400 seeds: health, speed and the seed after it.
@Test func combatWormheadStats() {
    let expected: [(CombatDifficulty, early: UInt32, late: UInt32)] = [
        (.easy, 0x06d53def, 0xcd50734e), (.normal, 0xa619b1f7, 0x1608fa6e), (.hard, 0x718317d9, 0x718317d9),
    ]
    for (difficulty, early, late) in expected {
        for map in GroanerMap.allCases {
            var check = Checksum()
            for i in 0..<400 {
                var random = CombatRandom(seed: UInt32(1514 + i))
                let stats = GroanerStats(random: &random, rules: CombatRules(difficulty: difficulty), map: map)
                check.mix(stats.healthQ12)
                check.mix(stats.speedQ12)
                check.mix(Int(random.seed))
            }

            #expect(check.value == (map == .map2S00 ? early : late), "\(map) \(difficulty)")
        }
    }
}

/// 32 directions, 161 distances up to 20 m and six pairs of noise and wall in each light.
@Test func combatWormheadSenses() {
    let expected: [(EnemyLight, early: UInt32, late: UInt32)] = [
        (.day, 0x7ffb42bc, 0xb1117c1c), (.lamp, 0x3d7b746f, 0x39b60356), (.dark, 0xd130041d, 0xe1bbe817),
    ]
    for (light, early, late) in expected {
        for map in GroanerMap.allCases {
            let senses = GroanerSenses(map, light: light)
            var check = Checksum()
            for direction in 0..<32 {
                for step in 0...160 {
                    for noise in [0, 40, 80, 120, 160, 90] {
                        let seen = senses.detect(
                            distance: step * 512, turn: GroanerMovement.signed(-(direction * 128 + 5)), noise: noise,
                            wall: noise == 90)
                        check.mix(seen ? 1 : 0)
                    }
                }
            }

            #expect(check.value == (map == .map2S00 ? early : late), "\(map) \(light)")
        }
    }
}

/// func_8006FD90 looks from the enemy's middle to Harry's. With the flashlight on the ray is level, 6553/4096 m
/// above Harry's feet, so a wall of 1.3 m close to the enemy hides him by day only.
@Test func combatLampSight() throws {
    for (height, hidden) in [
        (Float(1.3), [true, false, true]), (1.7, [true, true, true]), (0.4, [false, false, false]),
    ] {
        let wall = StreetBarrier(start: [-2, -1], end: [2, -1], radius: 0, height: height)
        let trace = PursuitTrace(origin: .zero, collision: try combatStreet(walls: [wall]), actors: [])
        for (light, blocked) in zip(EnemyLight.allCases, hidden) {
            #expect(trace.sightBlocked(to: [0, 0, -3], eyeHeight: 0.5, light: light) == blocked, "\(height) \(light)")
        }
    }
}

/// Every overlay with a Groaner or a Wormhead: its enemies, how well they hear and how far they see.
@Test(.needsDisc)
func combatWormheadMaps() throws {
    /// The overlay is loaded here.
    let base = 0x800c_b370
    /// `addiu a2, zero, hearing` before the call of func_80070360.
    let loadsHearing = 0x2406_0000
    let places: [GroanerMap: (update: Int, hearing: Int, sights: Int)] = [
        .map2S00: (0x19920, 0x1a258, 0x25820), .map2S02: (0x181a8, 0x18978, 0x21bfc),
        .map4S02: (0x185a8, 0x18d78, 0x21bdc), .map5S01: (0x19cc8, 0x1a498, 0x24464),
        .map6S00: (0x19354, 0x19b24, 0x244c4),
    ]
    let disc = try TestDisc.library()
    for map in GroanerMap.allCases {
        let overlay = try disc.file("VIN/\(map.rawValue).BIN"), place = try #require(places[map])
        // Groups at +0x24c, update pointers from +0x198 by character ID.
        let groups = Set((0..<4).map { overlay.u8(0x24c + $0) })
        #expect(groups.contains(4) == (map.species == .groaner) && groups.contains(5) == (map.species == .wormhead))
        #expect(groups.contains(2) == (map.species == .groaner) && groups.contains(3) == (map.species == .wormhead))
        #expect(overlay.u32(0x198 + 4 * 4) == base + place.update && overlay.u32(0x198 + 4 * 5) == base + place.update)
        #expect(overlay.u32(0x198 + 4 * 2) == overlay.u32(0x198 + 4 * 3))

        for (index, light) in [EnemyLight.dark, .lamp, .day].enumerated() {
            let senses = GroanerSenses(map, light: light), row = place.sights + 8 * index
            #expect(overlay.u32(place.hearing) == loadsHearing + senses.hearing)
            #expect(overlay.u32(row) == senses.sight.base && overlay.u32(row + 4) == senses.sight.reach)
        }
    }
}

/// PAL DG2 and BD2, walked by a separate reader. No packet has the semitransparency bit, but every visible color of
/// their palettes has the STP bit, as in SLT and CLD2. Harry and the enemies of the day have none. The weapons have it
/// too, but the original draws them like a part of the map, which takes the fog.
@Test(.needsDisc)
func combatNightModels() throws {
    let assets = try TestDisc.combatAssets()
    #expect(assets.wormhead.triangles == 264 && assets.dog.triangles == 250)
    #expect(assets.nightFlutter.triangles == 232 && assets.airScreamer.triangles == 228)
    #expect(!assets.wormhead.translucent && !assets.nightFlutter.translucent)
    let dark = [assets.wormhead, assets.nightFlutter, assets.scratcher.model, assets.stalker.model]
    let weapons = Weapon.allCases.map { assets[$0].model }
    #expect(dark.allSatisfy(\.masked) && weapons.allSatisfy { !$0.masked })
    let pale = [
        assets.hero, assets.dog, assets.airScreamer, assets.creeper.model, assets.romper.model, assets.mumbler.model,
    ]
    #expect(pale.allSatisfy { !$0.masked })
    #expect(assets.wormhead.motionPath == "ANIM/DOG.ANM" && assets.nightFlutter.motionPath == "ANIM/BIRD.ANM")
}

/// AirScreamer_Init with 400 seeds: health and the seed after it.
@Test func combatNightFlutterHealth() {
    let expected: [(AirSpecies, [UInt32])] = [
        (.airScreamer, [0x3242d5f0, 0xc33b5be4, 0xbea6e478]), (.nightFlutter, [0x28728de8, 0xb96b13dc, 0xb4d69c70]),
    ]
    for (species, checks) in expected {
        for (difficulty, value) in zip(CombatDifficulty.allCases, checks) {
            var check = Checksum()
            for i in 0..<400 {
                var random = CombatRandom(seed: UInt32(1514 + i))
                check.mix(AirHealth(species, difficulty: difficulty, random: &random).value)
                check.mix(Int(random.seed))
            }

            #expect(check.value == value, "\(species) \(difficulty)")
        }
    }
}

/// Ten heights, four speeds and a free or blocked way ahead: whether it leaves the glide, how it leaves a ledge
/// and whether it may launch. In the dark only a Night Flutter on Hard glides.
@Test(.needsDisc)
func combatNightFlutterGlide() throws {
    let assets = try TestDisc.combatAssets()
    let wall = StreetBarrier(start: [-3, -1], end: [3, -1], radius: 0, height: 20)
    let streets = [try combatStreet(walls: [wall]), try combatStreet()]
    for species in AirSpecies.allCases {
        for difficulty in CombatDifficulty.allCases {
            for light in EnemyLight.allCases {
                var check = Checksum(), launches = 0
                for y in [0, -300, -818, -819, -820, -2866, -2867, -2868, -5000, -20000] {
                    for speed in [0, 6144, 6145, 9000] {
                        for street in streets {
                            var field = AirField(
                                player: [0, 0, 20480], collision: street, ceilings: AirCeilings([], around: .zero))
                            field.difficulty = difficulty
                            field.light = light
                            var random = CombatRandom()
                            var glider = AirScreamer(
                                .scratch, species: species, at: [0, y, 0], yaw: 0, field: field, assets: assets,
                                random: &random)
                            glider.movement.forward = speed
                            var walker = AirScreamer(
                                .standBite, species: species, at: [0, y, 0], yaw: 0, field: field, assets: assets,
                                random: &random)
                            walker.movement.forward = speed
                            try #require(glider.gliding && walker.standing)

                            // The controllers of the port use steps 4 and 2, the C returns 1 and 2 or 2 and 1.
                            let exit = glider.glideExit(field), drop = walker.drop(field, random: &random)
                            let launch = walker.canLaunch(field, random: &random)
                            check.mix(exit == 4 ? 1 : exit)
                            check.mix(drop == 4 ? 2 : drop == 2 ? 1 : 0)
                            check.mix(launch ? 1 : 0)
                            launches += launch ? 1 : 0
                        }
                    }
                }

                let grounded = light == .dark && !(species == .nightFlutter && difficulty == .hard)
                #expect(launches == (grounded ? 0 : 40), "\(species) \(difficulty) \(light)")
                #expect(check.value == (grounded ? 0x3c2bba80 : 0x64f3b022), "\(species) \(difficulty) \(light)")
            }
        }
    }
}

@Test(.needsDisc)
func combatNightFlutterCues() throws {
    let assets = try TestDisc.combatAssets()
    let day = assets.airFrames.sounds, night = assets.airFrames.nightSounds
    #expect(night.map(\.cue.id) == day.map(\.cue.id) && night.map(\.volume) == day.map(\.volume))
    let own = zip(day, night).filter { $0.cue != $1.cue }.map(\.1.cue)
    #expect(
        own == [
            .nightCry, .nightPain, .nightCall, .nightAttack, .nightDeath, .nightHoverWing, .nightGlideWing,
            .nightTransition,
        ])
    #expect(own.allSatisfy { $0.bank == .night })
}

private func nightPractice(_ opponents: CombatOpponents, _ difficulty: CombatDifficulty = .normal) throws -> World {
    var world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: try TestDisc.combatAssets())
    world.reset(combatRules: CombatRules(difficulty: difficulty, opponents: opponents))
    return world
}

/// A regression of the wiring in the street, not evidence of fidelity.
@Test(.needsDisc)
func combatWormheadEncounter() throws {
    var world = try nightPractice(.wormheads, .hard)
    let pair = try #require(world.combat).dogs
    #expect(pair.count == 2 && pair.allSatisfy { $0.phase == .patrol && $0.form.map == .map4S02 })
    #expect(
        pair.allSatisfy { $0.form.model?.name == "DG2" && $0.form.height == GroanerForm(world.combatAssets!).height })

    // Three metres ahead by day is well inside 4 m plus up to 6 m of sight.
    let health = try #require(world.combat).injury.health
    var cues: Set<CombatCue> = [], chased = false
    for _ in 0..<1200 {
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
        guard let scene = world.combat else { break }
        chased = chased || scene.dogs.contains { $0.phase == .chase }
        for case .cue(let cue) in scene.sounds.map(\.sample) { cues.insert(cue) }
    }
    #expect(chased && (world.combat?.injury.health ?? 0) < health)
    #expect(cues.contains(.bite) && cues.contains(.chase))
}

/// A regression of the wiring in the street, not evidence of fidelity.
@Test(.needsDisc)
func combatNightFlutterEncounter() throws {
    var world = try nightPractice(.nightFlutter)
    let bird = try #require(world.combat?.bird)
    #expect(bird.species == .nightFlutter && bird.model.name == "BD2" && bird.control == .hoverPursue)

    var cues: Set<CombatCue> = []
    for _ in 0..<1200 {
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
        guard let scene = world.combat else { break }
        for case .cue(let cue) in scene.sounds.map(\.sample) { cues.insert(cue) }
    }
    #expect(cues.contains(.nightHoverWing) && cues.contains(.nightAttack))
    #expect(cues.isDisjoint(with: [.airAttack, .airHoverWing, .airGlideWing, .airTransition, .airPain, .airDeath]))
}
