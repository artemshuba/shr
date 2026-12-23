import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

// Regressions of the wiring in the street, not evidence of fidelity.

private func practice(_ opponents: CombatOpponents, _ difficulty: CombatDifficulty = .normal) throws -> World {
    let disc = try TestDisc.library()
    var world = World(map: try disc.map(.opening, loadStory: false), combatAssets: try CombatAssets(disc))
    world.reset(combatRules: CombatRules(difficulty: difficulty, opponents: opponents))
    return world
}

private extension World {
    var puppets: [Puppet] { (combat?.enemies ?? []).compactMap { $0 as? Puppet } }
}

/// With another one close by a Nurse grabs. Harry shakes her off, and the pair goes on to hurt him.
@Test(.needsDisc)
func combatNurseEncounter() throws {
    var world = try practice(.nurses)
    #expect(world.puppets.map(\.look) == [PuppetLook(head: 0, palette: 0), PuppetLook(head: 1, palette: 1)])
    #expect(world.puppets.map(\.health.amount) == [1_638_400, 2_662_400])

    var cues: Set<CombatCue> = [], held = false, released = false, bank: HarryReaction?
    for tick in 0..<(120 * 30) {
        let pinned = world.combat?.injury.pin?.stage == .held
        world.combatKey(.attack, down: pinned && (tick / 6).isMultiple(of: 2))
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
        let scene = try #require(world.combat)
        if let pin = scene.injury.pin, pin.stage == .held {
            #expect(pin.hold == .torso && world.puppets.contains { $0.control.state == .grab })
            held = true
            bank = scene.reaction
        }
        released = released || (held && scene.injury.pin == nil && !scene.injury.dead)
        for case .cue(let cue) in scene.sounds.map(\.sample) { cues.insert(cue) }
        if released && scene.injury.health < 409_600 { break }
    }
    #expect(held && released && bank == .embraced)
    #expect(try #require(world.combat).injury.health < 409_600)
    #expect(cues.isSuperset(of: [.puppetStep]))
}

/// Alone he only slashes, until Harry is dead.
@Test(.needsDisc)
func combatDoctorEncounter() throws {
    var world = try practice(.doctor, .hard)
    #expect(world.puppets.map(\.assets.species) == [.doctor] && world.combat?.enemies.count == 1)

    var states: Set<PuppetControl.State> = [], cues: Set<CombatCue> = []
    for _ in 0..<(120 * 40) where world.combat?.injury.dead == false {
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
        world.puppets.forEach { states.insert($0.control.state) }
        for case .cue(let cue) in world.combat?.sounds.map(\.sample) ?? [] { cues.insert(cue) }
    }
    #expect(world.combat?.injury.dead == true && states.contains(.slash) && !states.contains(.grab))
    #expect(cues.contains(.puppetStep) && cues.isDisjoint(with: [.nurseTriumph, .nurseMoan, .nurseGroan]))
}

/// The shotgun puts a Nurse on the ground. She bleeds once Harry turns to someone else, and nothing stops at her.
@Test(.needsDisc)
func combatNurseDeath() throws {
    var world = try practice(.nurses, .easy)
    world.combatKey(.select(.shotgun), down: true)
    world.combatKey(.aim, down: true)

    var fallen = false, gone: Int?
    for tick in 0..<(120 * 60) where gone == nil && world.combat?.injury.dead == false {
        world.combatKey(.attack, down: tick > 48 && (tick / 24).isMultiple(of: 2))
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
        fallen = fallen || world.puppets.contains { $0.control.fallen && $0.solid }
        gone = world.puppets.firstIndex { $0.health.gone }
    }
    // A pool starts to show within two seconds.
    for _ in 0..<240 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }

    let body = world.puppets[try #require(gone)]
    #expect(fallen && !body.solid && body.control.fallen)
    #expect(world.combat?.effects.pools.isEmpty == false)
}
