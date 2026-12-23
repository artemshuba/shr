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
        25: [0x6b6be1c2, 0x3acfa119, 0x890b4c8e, 0x66703f32, 0xd5f094b1, 0x3151b7aa, 0xd93e7b2f],
        120: [0x52bf4ab8, 0xf32fe8ed, 0xbbc66dd4, 0x0786e35a, 0x1517788d, 0x66b5ed6d, 0xb55e26ce],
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
            0x380711f5, 0xd26926e1, 0x1fa695f2, 0x35232e55, 0xfc727715, 0x729b9194, 0x71f7d212, 0x3452b8e9,
            0x9f77fe59, 0x189aec7c, 0x77f1e225, 0x98470b79, 0x027e1d0b, 0x5d23896b, 0x63b53b75, 0xc5383dc2,
            0x7ad73468, 0xc03d4f32, 0xefe4b610, 0x8b647f7f, 0xe5cfec6c, 0xf970e645, 0xc63d20d6, 0xf1449696,
            0x48527e72, 0x590fb58f, 0x4e85ed05, 0x83ff18d0, 0x1edc6fb3, 0x2070281e, 0x596da4de, 0x14901caa,
            0x8991cd55, 0xe618793e,
        ],
        120: [
            0x82217a06, 0xbc7ff6c2, 0xa9a58663, 0xe61c3781, 0x61862f00, 0x9331c4e5, 0x184d8d23, 0x613231f7,
            0x17d4dc72, 0x091bedb3, 0x387c6b6c, 0xfd1f200a, 0x9408c0b2, 0xe790927a, 0xbb8d5b5b, 0xa61186a7,
            0x56661a87, 0x52c9a6e6, 0xdf7e3820, 0xba21ff7d, 0x952f0588, 0x6b974e12, 0x451418b3, 0x99ea1042,
            0x0d8c9096, 0xaad91b13, 0x4df3811e, 0xa2e1ee73, 0xc4f4fc3e, 0x13925dec, 0x6e01a995, 0x427d665b,
            0x362a8177, 0xc71e290c,
        ],
    ]
    let toughened: [Int: [UInt32]] = [
        25: [
            0x08ff11f5, 0x766526e1, 0xc3a295f2, 0x35232e55, 0x80227715, 0x93e79194, 0x2d85ba12, 0x3452b8e9,
            0x70e61e59, 0xf740207c, 0x403b5e95, 0x3d00eb79, 0xa737fd0b, 0xc533a96b, 0x2a951f75, 0x52d23dc2,
            0x8afc4468, 0x2c794f32, 0x11831a10, 0xa0e47f7f, 0x9d0bec6c, 0x870bce45, 0xe23d20d6, 0x67449696,
            0xb9094172, 0x70e68f8f, 0xd7c1ed05, 0xe1bf18d0, 0x94186fb3, 0xb8d4281e, 0x626da4de, 0x15501caa,
            0x8991cd55, 0xe618793e,
        ],
        120: [
            0xa4a57a06, 0xa483f6c2, 0xf0a58663, 0xe61c3781, 0x91362f00, 0x323f94e5, 0xf152a523, 0x613231f7,
            0x5ff0dc72, 0x4ba4a5b3, 0xb915be1e, 0xdb83200a, 0x726cc0b2, 0x1ab8927a, 0x74ee435b, 0xf70d86a7,
            0x9575fa87, 0x2041a6e6, 0xb1dc5020, 0xfa25ff7d, 0x54b30588, 0x24839e12, 0x891418b3, 0x796a1042,
            0xdd14b396, 0x3a50a42b, 0x7473811e, 0x165dee73, 0x05f4fc3e, 0x8b125dec, 0x8881a995, 0x1979665b,
            0x362a8177, 0xc71e290c,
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
