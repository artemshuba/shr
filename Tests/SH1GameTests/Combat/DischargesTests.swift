import SH1Assets
import SHCore
import Testing
import simd
@testable import SH1Game

/// Every shot and puff of exhaust is on record, with the way of the barrel, even without a free slot for its sprites.
@Test
func dischargesRecordShotsAndExhaust() throws {
    var effects = CombatEffects(), random = CombatRandom()
    effects.shoot(at: [1, 1.4, -2], yaw: 1024, pitch: 0, weapon: .rifle, random: &random)
    effects.exhaust(at: [0, 1, 0], weapon: .chainsaw, random: &random)

    let latest = effects.discharges.latest
    #expect(latest.map(\.serial) == [0, 1])
    #expect(latest.map(\.weapon) == [.rifle, .chainsaw])
    #expect(latest[0].point == [1, 1.4, -2] && latest[1].kind == .exhaust)

    // The strips of the flash lie along the same way. The first step shows them.
    let step = CombatStep(delta: 34, control: 0), camera = CameraPose(position: .zero, yaw: 0, pitch: 0)
    effects.advance(
        step, camera: camera, surface: { _ in BloodSurface(height: 0, material: 0) }, random: &random
    ) { _ in .zero }
    let flash = try #require(effects.flash)
    let strip = flash.strip(0), middle = strip.reduce(.zero, +) / Float(strip.count)
    guard case .shot(let way) = latest[0].kind else {
        Issue.record("Not a shot")
        return
    }

    #expect(abs(simd_length(way) - 1) < 1e-4)
    #expect(simd_dot(simd_normalize(middle - flash.muzzle), way) > 0.9)

    for _ in 0..<200 { effects.shoot(at: .zero, yaw: 0, pitch: 0, weapon: .handgun, random: &random) }
    #expect(effects.discharges.latest.last?.serial == 201)
    #expect(effects.discharges.latest.count == 16)
}

/// The exhaust draws the same random numbers as the smoke alone, so the record leaves the game's order as it is.
@Test
func dischargesDrawNoRandomNumbers() {
    var recorded = CombatEffects(), plain = CombatEffects()
    var first = CombatRandom(), second = CombatRandom()
    recorded.exhaust(at: .zero, weapon: .chainsaw, random: &first)
    plain.smoke(at: .zero, weapon: .chainsaw, random: &second)
    #expect(first.rand16(.flash) == second.rand16(.flash))
    #expect(plain.discharges.latest.isEmpty)
}

/// The flash of Cybil's pistol keeps to her hand while Harry's own follows his.
@Test
func flashesFollowTheirOwners() throws {
    var effects = CombatEffects(), random = CombatRandom()
    effects.shoot(at: [1, 1, 0], yaw: 0, pitch: 1024, weapon: .handgun, random: &random)
    effects.shoot(at: [5, 1, 0], yaw: 0, pitch: 1024, weapon: .handgun, owner: 0, random: &random)
    let step = CombatStep(delta: 34, control: 0), camera = CameraPose(position: .zero, yaw: 0, pitch: 0)
    func advance() {
        effects.advance(
            step, camera: camera, surface: { _ in BloodSurface(height: 0, material: 0) }, random: &random
        ) { _ in .zero }
    }

    advance()
    #expect(effects.flashes.count == 2)

    effects.follow([6, 1, 0], owner: 0)
    advance()
    let own = try #require(effects.flashes.first { $0.owner == nil })
    let other = try #require(effects.flashes.first { $0.owner == 0 })
    #expect(own.muzzle.x == 1 && other.muzzle.x == 6)
}
