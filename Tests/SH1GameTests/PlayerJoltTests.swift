import SH1TestSupport
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// The machine code of the PAL disc with these shoves: ratan2 (0x80099F84), SquareRoot0 (0x80096B34), Math_Sin and
/// Math_Cos, the store of the speed in Player_LogicUpdate (0x80071C94), and Player_PositionUpdate
/// (0x8007BCC0) up to its call of Collision_WallDetect, on level ground in a frame of 163/4096 s.
private enum JoltReference {
    /// Shove X, Y, Z, then the way along X and Z. All native Q12.
    static let rows: [[Int]] = [
        [0, 0, 1024, 0, 0],
        [1024, 0, 0, 0, 0],
        [-700, 100, 700, -196, 195],
        [3000, -500, -5000, -517, 861],
        [-1175, 183, -7081, 144, 870],
        [-3338, 836, -6300, -368, -694],
        [7168, 0, 0, 0, 0],
        [0, 0, -7168, 0, 0],
        [985, 2, -277, -63, 17],
        [4913, 5060, -1278, -223, 57],
        [54, -1700, -1139, -8, 161],
        [-1838, 143, -890, 125, 61],
        [-109, -298, -973, 5, 46],
        [939, 5189, -4855, -14, 68],
        [-631, 7038, 1201, 115, -220],
        [6496, -2987, -503, -280, 21],
        [252, -308, -943, -11, 37],
        [4563, -2841, -27, -334, 2],
        [6404, 1536, 2828, -442, -196],
        [-941, -347, -204, 42, 9],
        [5643, 3568, 2607, -350, -162],
        [316, 573, 1940, -17, -99],
        [616, -5088, -1622, -47, 122],
        [954, -1231, -6996, -58, 422],
        [0, 2048, 0, 0, 0],
        [0, 700, 0, 0, 1241],
        [0, -1500, 0, 0, 866],
        [0, 3411, 0, 0, -1212],
    ]
}

@Test(.needsDisc)
func playerJoltMatchesTheMachineCode() throws {
    let angle = try TestDisc.combatAssets().angle
    for row in JoltReference.rows {
        let way = PlayerJolt(push: [row[0], row[1], row[2]]).offset(angle: angle)
        #expect(way == [row[3], row[4]], "\(row)")
    }
}

/// Rows 57 and 58 of g_Items_WeaponAttackInfos shove with 1024, and Combat_HitApply 1332 gives each sample only its
/// share of that. The samples of a slash that passes through a Harry who stands still go different ways.
@Test(.needsDisc, arguments: [25, 120])
func slashShovesByItsShare(hz: Int) throws {
    let assets = try TestDisc.combatAssets().nurse, collision = try combatStreet()
    let harry = SIMD3(0, 0, 3000)
    var puppet = Puppet(
        at: .zero, yaw: 0, spawn: .allCases[0], look: PuppetLook(head: 0, palette: 0), difficulty: .normal,
        assets: assets)
    var random = CombatRandom(seed: 1), shares = 0, push = SIMD3<Double>.zero
    for tick in 0..<(hz * 20) {
        let step = CombatStep(
            delta: (tick + 1) * 4096 / hz - tick * 4096 / hz, control: hz == 25 || tick % 5 == 0 ? 163 : 0)
        let view = PuppetView(
            point: harry, yaw: 2048, noise: 0, light: .day, health: 409_600, protected: false, held: false,
            struck: false, accompanied: false, step: step)
        let probe = WallProbe(walls: [], from: [puppet.positionQ12.x, puppet.positionQ12.z], player: [0, harry.z])
        let result = puppet.advance(
            view,
            in: .init(
                harry: .harry(CombatSpace.world(harry)), collision: collision, obstacles: [], targeted: false),
            probe: probe, hidden: { false }, random: &random
        ) { _, _, _, _ in }
        guard let strike = result.strike else {
            if shares > 0 { break }
            continue
        }

        shares += strike.share * strike.points.count
        push += SIMD3<Double>(strike.push)
        let length = simd_length(SIMD3<Double>(strike.push))
        // The square root of the original rounds down, so its unit vector can be a little longer than one.
        #expect(length <= Double(1024 * strike.share * strike.points.count) / 4096 * 1.02 + 4)
    }
    #expect(shares > 2048 && (256...1024).contains(simd_length(push)))
}

/// What a slash gives before the next poll goes together, like the samples of one frame of the original.
@Test func slashIsOneBlow() {
    var injury = PlayerInjury()
    func cut(_ push: SIMD3<Int>) { injury.contact(4096, from: 0, attack: PuppetSlash.nurse.rawValue, push: push) }
    cut([10, 0, 5])
    let isHurt = injury.receive(heading: 0, changingGait: false), early = injury.takeJolt(isPoll: false)
    cut([20, 1, 6])
    let isHurtAgain = injury.receive(heading: 0, changingGait: false), blow = injury.takeJolt(isPoll: true)
    cut([30, 0, 7])
    _ = injury.receive(heading: 0, changingGait: false)
    let late = injury.takeJolt(isPoll: true)
    #expect(isHurt && !isHurtAgain && early == .none && blow.push == [30, 1, 11] && late == .none)
}
