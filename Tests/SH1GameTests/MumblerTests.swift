import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

// The seven PAL overlays with a Mumbler in their enemy groups. Offsets from the
// update pointer of character ID 9. The pairs and the motions equal those of
// MAP7_S02, and CLD4.ILM has 256 triangles without a semitransparent packet.
@Test(.needsDisc, arguments: StalkerMap.allCases.filter { $0 != .map7S02 })
func combatMumblerAssets(_ map: StalkerMap) throws {
    let disc = try TestDisc.library()
    let bank = try StalkerAssets(disc, map: map), stalker = try StalkerAssets(disc)
    #expect(bank.map == map && map.species == .mumbler && map.keepsBody)
    #expect(bank.model.name == "CLD4" && bank.model.triangles == 256 && !bank.model.translucent)
    #expect(bank.harryBank == stalker.harryBank)

    for motion in StalkerMotion.allCases {
        let own = bank.tracks[motion], other = stalker.tracks[motion]
        #expect(own.keys == other.keys && own.link == other.link && own.rate == other.rate && own.next == other.next)
    }

    let overlay = try disc.file("VIN/\(map.rawValue).BIN")
    for offset in [0x1bc, map.offsets.grab, map.offsets.swipe] {
        var mutated = overlay
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try StalkerAssets.validate(mutated, as: map) }
    }
}

// The C of combatStalkerHull with the collision records of MAP1_S01, which
// MAP1_S03 shares. The other four maps hold those of MAP7_S02.
@Test(.needsDisc)
func combatMumblerHull() throws {
    let disc = try TestDisc.library()
    let expected: [UInt32] = [
        0x8881372b, 0x56197b0d, 0x37a5ac16, 0x9b40885f, 0x96aa0a69, 0x892a131b, 0xa40168a1, 0xd23790b5,
        0x4f81568d, 0x5a77bb8f, 0xc7c2afd6, 0x1e17647f, 0x1b69187f, 0xfa576745, 0xdfe60523, 0x163b42c1,
        0x0f802209, 0x30c60b3a, 0xd92fc71d, 0x1ec9ebff, 0x2dea18a4, 0x13ffc3cd, 0xff7ca005, 0xc525e011,
        0x9eef7fe4, 0x6c290fef, 0x9b4b8468, 0xe4397ec0, 0xe4397ec0, 0xece99038, 0x6de96b45, 0xfe665680,
        0x60283bae, 0x0ee199db, 0xf75d2179, 0x8881372b, 0x37a5ac16, 0x56197b0d, 0xdc55db9f,
    ]
    let usual = try nativeHulls(StalkerAssets(disc)).checks
    for map in StalkerMap.allCases where map != .map7S02 {
        let own = map == .map1S01 || map == .map1S03
        #expect(try nativeHulls(StalkerAssets(disc, map: map)).checks == (own ? expected : usual), "\(map)")
    }
}

// The C of combatStalkerPursuit built as MAP1_S00: the paths with the
// flashlight on and off. In daylight the maps do not differ.
@Test(.needsDisc)
func combatMumblerPursuit() throws {
    let disc = try TestDisc.library()
    let expected: [Int: [UInt32]] = [
        25: [0x3b2d1b61, 0xfbf7a87d, 0x9d0d558b, 0x66703f32, 0xabed9f5e, 0x9db74e00, 0xd93e7b2f],
        120: [0xfde39a90, 0x671e3175, 0xbfa3a621, 0x6a61e4e5, 0xbcd1882f, 0x8670b29b, 0x80907e1e],
    ]
    let dim = StalkerPursuitReplay.cases.enumerated().filter { $0.element.light != .day }
    for map in [StalkerMap.map1S00, .map1S01] {
        let assets = try StalkerAssets(disc, map: map)
        for hz in [25, 120] {
            let checks = try #require(expected[hz])
            #expect(checks.count == dim.count)
            for (check, (i, q)) in zip(checks, dim) {
                #expect(q.run(i, hz: hz, assets: assets) == check, "\(map), pursuit \(i) at \(hz) Hz")
            }
        }
    }
}

// The C and the paths of combatStalkerVoice built as MAP1_S00 and as MAP6_S03,
// with the character ID of the Mumbler. func_800622B8 only records its
// scatter index, which takes the place of the cries in the row, so the draws of
// the pool are absent. A dead body stays until the end of its path.
@Test(.needsDisc)
func combatMumblerDamage() throws {
    let disc = try TestDisc.library(), collision = try combatStreet()
    let school: [Int: [UInt32]] = [
        25: [
            0x991ec1b5, 0x338a26e1, 0xa5bb3ad6, 0xe846ca3b, 0x656469f6, 0x4bc75bb7, 0xa4197ab4, 0x3452b8e9,
            0x9c7c1c3e, 0x85507096, 0x77f1e225, 0x98470b79, 0x027e1d0b, 0x5d23896b, 0x63b53b75, 0x3df06d82,
            0x7ad73468, 0x89b82b75, 0xdeaf02a3, 0xb6b396ff, 0xc72f1069, 0x41f99fe1, 0xd0b26902, 0x498aa2ba,
            0x48527e72, 0x590fb58f, 0x4e85ed05, 0x4e29c8d0, 0x1edc6fb3, 0x057bd276, 0x69d12a5e, 0x14901caa,
            0x8991cd55, 0xe618793e,
        ],
        120: [
            0xfe5f98d8, 0x2fd6c1ec, 0x1a2c107f, 0xe826597b, 0xa6d0a945, 0x929679ee, 0xad47d5be, 0x613231f7,
            0x85877487, 0x8c00d783, 0x387c6b6c, 0xfd1f200a, 0x9408c0b2, 0xe790927a, 0xbb8d5b5b, 0x798a6845,
            0x56661a87, 0xccea0645, 0x69164161, 0x4ec23d06, 0x7a4637c7, 0xde00e6ab, 0xff3e6089, 0x8f0bdef2,
            0x0d8c9096, 0xaad91b13, 0x4df3811e, 0xca011457, 0xc4f4fc3e, 0x5337ccff, 0x03b7652f, 0x427d665b,
            0x362a8177, 0xce5a7eb8,
        ],
    ]
    let toughened: [Int: [UInt32]] = [
        25: [
            0x6a16c1b5, 0xd78626e1, 0x49b73ad6, 0xe846ca3b, 0xe91469f6, 0x6d135bb7, 0x5fa762b4, 0x3452b8e9,
            0x6dea3c3e, 0x63f5a496, 0x403b5e95, 0x3d00eb79, 0xa737fd0b, 0xc533a96b, 0x2a951f75, 0xcb8a6d82,
            0x8afc4468, 0xf5f42b75, 0x006a66a3, 0xcc3396ff, 0x7e6b1069, 0x0a4f87e1, 0xecb26902, 0xfa0ea2ba,
            0xb9094172, 0x36bc158f, 0xd7c1ed05, 0xabe9c8d0, 0x94186fb3, 0x9ddfd276, 0x72d12a5e, 0x15501caa,
            0x8991cd55, 0xe618793e,
        ],
        120: [
            0x20e398d8, 0x17dac1ec, 0x612c107f, 0xe826597b, 0xd680a945, 0x31a449ee, 0x4babd5be, 0x613231f7,
            0xcda37487, 0xce898f83, 0xb915be1e, 0xdb83200a, 0x726cc0b2, 0x1ab8927a, 0x74ee435b, 0xca866845,
            0x9575fa87, 0x016a0645, 0x3b745961, 0x0dc63d06, 0x39ca37c7, 0xcc9366ab, 0x433e6089, 0x6e8bdef2,
            0xdd14b396, 0x3c42bc2b, 0x7473811e, 0x3d7d1457, 0x05f4fc3e, 0xcab7ccff, 0x1e37652f, 0x1979665b,
            0x362a8177, 0xce5a7eb8,
        ],
    ]
    for (map, expected) in [(StalkerMap.map1S00, school), (.map6S03, toughened)] {
        let assets = try StalkerAssets(disc, map: map)
        var tally = HitTally()
        for hz in [25, 120] {
            let checks = try #require(expected[hz])
            #expect(checks.count == HitReplay.cases.count)
            for (i, q) in HitReplay.cases.enumerated() {
                tally.check = 0
                q.run(seed: 1514 + i, hz: hz, voiced: true, assets: assets, collision: collision, tally: &tally)
                #expect(tally.check == checks[i], "\(map), path \(i) at \(hz) Hz")
            }
        }
        #expect(tally.updates == 60030 && tally.removed == 0)
    }
}
