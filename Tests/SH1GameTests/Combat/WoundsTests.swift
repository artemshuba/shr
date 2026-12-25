import SH1Assets
import SHCore
import Testing
import simd
@testable import SH1Game

private func bleed(
    _ effects: inout CombatEffects, blood: BloodSource = .creeper, bullet: Wounds.Bullet? = nil,
    random: inout CombatRandom
) {
    effects.hit(
        at: [1, 1, -2], size: 3, owner: 0, blood: blood, anchor: [1, 0.8, -2.2], bullet: bullet,
        camera: CameraPose(position: .zero, yaw: 0, pitch: 0),
        surface: { _ in BloodSurface(height: 0, material: 0) }, random: &random)
}

/// Every hit is on record with its bullet, even without a free slot for its blood, and only the latest are kept.
@Test
func woundsRecordEveryHit() throws {
    var effects = CombatEffects(), random = CombatRandom()
    bleed(&effects, bullet: Wounds.Bullet(weapon: .rifle, way: [0, 0, -1]), random: &random)
    bleed(&effects, random: &random)

    let latest = effects.wounds.latest
    #expect(latest.map(\.serial) == [0, 1])
    #expect(latest.allSatisfy { $0.blood == .creeper && $0.size == 3 && $0.point == [1, 1, -2] })
    #expect(latest[0].bullet?.weapon == .rifle && latest[0].bullet?.way == [0, 0, -1])
    #expect(latest[1].bullet == nil)

    for _ in 0..<200 { bleed(&effects, random: &random) }
    #expect(effects.wounds.latest.last?.serial == 201)
    #expect(effects.wounds.latest.count == 48)
}

/// The bullet is only on record. It changes neither the original's blood nor its order of draws.
@Test
func woundsDrawNoRandomNumbers() {
    var shot = CombatEffects(), struck = CombatEffects()
    var first = CombatRandom(), second = CombatRandom()
    bleed(&shot, bullet: Wounds.Bullet(weapon: .handgun, way: [1, 0, 0]), random: &first)
    bleed(&struck, random: &second)
    #expect(first.seed == second.seed)
}

/// A scene that cuts to another place leaves nothing in the air, and what follows counts on.
@Test
func scenesClearTheRecords() {
    var effects = CombatEffects(), random = CombatRandom()
    bleed(&effects, random: &random)
    effects.shoot(at: .zero, yaw: 0, pitch: 0, weapon: .handgun, random: &random)
    #expect(effects.wounds.clearing == nil && effects.discharges.clearing == nil)

    effects.clearBlood()
    #expect(effects.wounds.latest.isEmpty && effects.discharges.latest.isEmpty)
    #expect(effects.wounds.clearing == 0 && effects.discharges.clearing == 0)

    bleed(&effects, random: &random)
    #expect(effects.wounds.latest.map(\.serial) == [1])
}

/// Combat_HitApply lets a Bloodsucker bleed least, whatever hits it.
@Test
func bloodsuckersBleedLeast() {
    var effects = CombatEffects(), random = CombatRandom()
    bleed(&effects, blood: .bloodsucker, bullet: Wounds.Bullet(weapon: .shotgun, way: [0, 0, -1]), random: &random)
    #expect(effects.wounds.latest.map(\.size) == [1])
}
