import Foundation
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Keys that a motion can leave and enter. The C harness walks the same
/// lists, a little wider than the native controllers do.
private struct StalkerMarks {
    let origins, entries: [Int]

    init(_ motion: StalkerMotion) {
        var origins = [0], entries = [0]
        switch motion {
        case .relapseLow, .relapseLowBehind:
            origins = Array(2...5)
            entries = Array(0...2)
        case .relapseMiddle, .relapseMiddleBehind:
            origins = Array(6...10)
            entries = Array(1...2)
        case .relapseHigh, .relapseHighBehind: origins = Array(11...21)
        case .relapseFrontLow:
            origins = Array(7...12)
            entries = Array(0...2)
        case .relapseFrontHigh:
            origins = Array(10...28)
            entries = Array(0...5)
        case .swipe:
            origins = Array(0...29)
            entries = Array(0...4)
        case .fallBack:
            origins = Array(0...10)
            entries = Array(0...2)
        case .fallFront:
            origins = Array(0...17)
            entries = [83, 23, 25, 27, 0]
        case .walk:
            origins = [15, 55, 7]
            entries = Array(0...15)
        case .grabFront, .grabBehind: origins = Array(0...29)
        case .hitBack, .hitFront: origins = Array(-1...6)
        case .hitThrown: origins = Array(-1...1)
        default: break
        }
        self.origins = origins
        self.entries = entries
    }
}

@Test(.needsDisc)
func combatStalkerAssets() throws {
    let disc = try TestDisc.library()
    let bank = try StalkerAssets(disc)
    #expect(bank.map == .map7S02 && bank.map.species == .stalker)
    #expect(bank.model.name == "CLD2")
    #expect(bank.model.frameCount == 507 && bank.model.jointCount == 16)

    // MAP7_S02 pairs read independently from +0x1c2bc.
    var check: UInt32 = 0
    for motion in StalkerMotion.allCases {
        let track = bank.tracks[motion]
        for value in [
            motion.rawValue, track.keys.lowerBound, track.keys.upperBound, track.link, track.rate,
            track.next?.rawValue ?? -1,
        ] {
            check = check &* 31 &+ UInt32(truncatingIfNeeded: value)
        }
    }
    #expect(check == 0x7bad95d3 && StalkerMotion.allCases.count == 39)
    #expect(bank.tracks[.grabFront].next == .holdFront && bank.tracks[.grabBehind].next == .holdBehind)
    #expect(bank.tracks[.finishStride].next == .swipe && bank.tracks[.sinkThrown].rate == -12 * 4096)

    let map = try disc.file("VIN/MAP7_S02.BIN")
    for offset in [0x1b4, 0x7d98, 0x7db8, 0x7e48, 0x9abc, 0xaf5c, 0xb284, 0xb6ac, 0xb80c] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try StalkerAssets.validate(mutated, as: .map7S02) }
    }
    // The walk loop, its status and keys, and the successor of a grab.
    for offset in [0x1c68c, 0x1c690, 0x1c69a, 0x1c712] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) {
            try EnemyTracks<StalkerMotion>(mutated, at: 0x1c2bc, frames: 507)
        }
    }
}

@Test(.needsDisc)
func combatStalkerHull() throws {
    // EUR Stalker_CollisionUpdate + Chara_CollisionShapeOffsetsUpdate at
    // ae9ba34, built with MAP7_S02 and the tables of the PAL overlay.
    // A pose without rows keeps the first record, as set before each call.
    let assets = try StalkerAssets(TestDisc.library())
    let expected: [UInt32] = [
        0x6d406320, 0x586c163f, 0x6ee9f0ac, 0x9a2a079d, 0x1115cf0a, 0x9ea40f0a,
        0x41558d66, 0x949c6fdc, 0xed39611d, 0xa7e4f2bd, 0x406085b1, 0x04e5971a,
        0x1a7c48a8, 0xb7792f18, 0x8645699d, 0xd3881a28, 0x418f5259, 0xf2fc20e0,
        0x5ea88d4f, 0xae33e0e1, 0x44c7f077, 0x121d0cac, 0xa4cf5ed6, 0xa752b5d4,
        0x177bc50c, 0xc59d12ed, 0x84105787, 0x816502f5, 0x816502f5, 0x8b9b3a30,
        0x22009815, 0x82621200, 0x24cb636e, 0xf71610df, 0x374ba1d3, 0x6d406320,
        0x6ee9f0ac, 0x586c163f, 0x1f735145,
    ]
    let hulls = nativeHulls(assets)
    #expect(hulls.count == 43540)
    for (i, motion) in StalkerMotion.allCases.enumerated() {
        #expect(hulls.checks[i] == expected[i], "Stalker collision, motion \(motion)")
    }
}

/// Every pose of every motion. The checks follow `StalkerMotion.allCases`.
func nativeHulls(_ assets: StalkerAssets) -> (checks: [UInt32], count: Int) {
    var checks = [UInt32](), count = 0
    for motion in StalkerMotion.allCases {
        let track = assets.tracks[motion]
        let marks = StalkerMarks(motion)
        var check: UInt32 = 0
        for origin in marks.origins {
            for entry in marks.entries {
                for active in [false, true] {
                    let stop = active ? track.keys.upperBound + (track.next == nil ? 1 : 0) : track.keys.lowerBound + 1
                    for key in track.keys.lowerBound..<stop {
                        for weight in stride(from: 0, to: 4096, by: 1001) {
                            var playback = StalkerPlayback(
                                motion, tracks: assets.tracks, key: key, fraction: active ? weight : 0)
                            if !active {
                                playback.link(motion)
                                playback.tick(delta: 4096, rate: weight, keys: key...key, following: motion)
                            }
                            let clock = StalkerClock(playback, origin: origin, entry: entry)
                            let hull = StalkerHull(clock, assets: assets)
                            let row = nativeHull(hull, yaw: (key * 17 + weight) & 4095, assets: assets)
                            for value in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: value) }
                            count += 1
                        }
                    }
                }
            }
        }
        checks.append(check)
    }
    return (checks, count)
}

private func nativeHull(_ hull: StalkerHull, yaw: Int, assets: StalkerAssets) -> [Int] {
    let shape = hull.shape ?? assets.shape(0, 0, fraction: 0)
    let cylinder = ActorCylinder(position: .zero, yaw: yaw, shape: shape)
    let q = GroanerMovement.q
    guard let box = cylinder.inner else { return [] }

    let center = CombatSpace.native(box.center)
    let offset = CombatSpace.native([cylinder.point.x, 0, cylinder.point.y])
    let reach =
        switch hull.reach {
        case .unchanged: 614
        case .fixed(let height): height
        case .aim: center.y
        }
    return [
        -q(box.top), -q(cylinder.bottom), -q(box.bottom), center.y, q(cylinder.radius), q(box.radius),
        center.x, center.z, offset.x, offset.z, reach,
    ]
}

@Test(.needsDisc)
func combatStalkerClock() throws {
    // EUR sharedFunc_800D6970 with the original Anim_BlendLinear,
    // Anim_PlayOnce and Anim_PlayLoop, then Stalker_CollisionUpdate.
    // Every status runs for four seconds from its first and last mark
    // while the speed climbs from 0 to 3.17 m/s and drops back.
    let assets = try StalkerAssets(TestDisc.library())
    let expected: [UInt32] = [
        0x53a70bcd, 0xfb974a7c, 0xc3045f17, 0xa6a40c76, 0x500ae31f, 0x4f09b427,
        0xd3babbfc, 0xc6e95fc4, 0xb0c7fb22, 0x098c190d, 0x9f97bb0e, 0x225f00d4,
        0x8a06b59e, 0xa58a4f20, 0x472ae8e6, 0x62ae8268, 0xb1b4807e, 0xe1c22902,
        0x2bccd9aa, 0x5586d52c, 0x2f2361e0, 0x2d75249e, 0xa799be28, 0x2e64f8cc,
        0x2e685884, 0xc376df98, 0x3a330458, 0x7c67d04c, 0xe6ae033a, 0xd10a2b3c,
        0x5bb2603e, 0x274da2ac, 0x1a29004a, 0x4e692a10, 0xfdcb4542, 0xc43ae83c,
        0xa23d2fd2, 0xcafc4bac, 0xe8f87dc6, 0x6081d43c, 0xc1061cdc, 0x5ad067dc,
        0x0eeebed0, 0xc5a25fec, 0x5696985a, 0x26ece7a6, 0x2ea37a02, 0xb8cafa0a,
        0x4fbf5602, 0x8e80a618, 0x5a1505da, 0xd9b41630, 0x16f102e6, 0x2a2f0f20,
        0xb95979b8, 0x17ac66a8, 0x6604cbc6, 0xd1731358, 0x3b67358c, 0x75a81662,
        0x1254e088, 0xb893b492, 0x7f13774c, 0xdb02bdce, 0x9e1ad619, 0x2321ae70,
        0x9cbcb80c, 0x3e247fce, 0xc9f5babc, 0xc3ec0114, 0xcaaeda66, 0x8fecc5b6,
        0xa9a8d532, 0xcf3bf02a, 0x324398bc, 0x2fac1df8, 0xdda74a34, 0x5d9b6560,
        0x5198bd9d, 0x5e496bc4, 0x43f284f1, 0x6bf9be5e, 0x39bdf6e3, 0x3ca8123a,
        0xcaee1f72, 0x28b93972, 0x16174f5f, 0xddedac4e, 0xa05e1a37, 0x1dc7f22a,
        0x69eef8a4, 0x5ce409c8, 0x29b7b200, 0xa4515988, 0xd79de34c, 0x92bb88a4,
        0xc1192680, 0x78ba2142, 0x613a298e, 0x978d0ebe, 0xe318aa18, 0xc608bc3a,
        0xdffb8b04, 0x0045444c, 0x43557568, 0xb44b73b8, 0x53152f50, 0xfd5e8b60,
        0xcb10acd8, 0x85b2b260, 0xb0fce63a, 0xa3e04e06, 0x3cf542ac, 0xcf576eb2,
        0x6c7133ae, 0x86fe88c4, 0x1fc7cc9b, 0xdddbc43e, 0x9c6011e0, 0x7090e736,
        0x8b889844, 0x97c74338, 0x3ff892fc, 0x4def8384, 0x95430cf6, 0x3c0f4bb8,
        0x2fe381b2, 0xf5215d40, 0xa4141d32, 0x958cea80, 0x2e8aab76, 0x5ca9af00,
        0xff559018, 0xfa760a84, 0x120e69d2, 0x9c4bc2a4, 0x6de7bb34, 0xd146245c,
        0xb334f5c0, 0x8aaefebc, 0xc072d042, 0xa89d11f4, 0x55c0c7f0, 0xbbde915e,
        0x0a54cf0a, 0xc6b5c816, 0xa16da7fc, 0x825bccc2, 0x290a7122, 0x077eba01,
        0xe4fed218, 0xc815620e, 0x431dedd3, 0x82b5f6b8, 0x4ad11ed2, 0xda850bc4,
    ]
    var index = 0, count = 0
    for hz in [25, 120] {
        for motion in StalkerMotion.allCases {
            for active in [false, true] {
                let marks = StalkerMarks(motion)
                let ends = [(marks.origins.first, marks.entries.first), (marks.origins.last, marks.entries.last)]
                var check: UInt32 = 0
                for (origin, entry) in ends {
                    let entry = try #require(entry)
                    var clock = StalkerClock(assets)
                    clock.link(motion)
                    if active {
                        // The reversed row starts where a hit finds it.
                        let first = assets.tracks[motion].keys.lowerBound + (motion.entersMidway ? entry : 0)
                        clock = StalkerClock(
                            StalkerPlayback(motion, tracks: assets.tracks, key: motion == .sinkThrown ? 165 : first))
                    }
                    clock.origin = try #require(origin)
                    clock.entry = entry
                    var aim = 0, top = 0
                    for tick in 0..<(hz * 4) {
                        let delta = ((tick + 1) * 4096) / hz - tick * 4096 / hz
                        clock.advance(delta: delta, speed: tick * 97 % 13000, assets: assets)
                        if let shape = StalkerHull(clock, assets: assets).shape {
                            aim = -GroanerMovement.q(shape.aim)
                            top = -GroanerMovement.q(shape.top)
                        }
                        let playback = clock.playback, sample = playback.sample
                        for value in [
                            playback.motion.rawValue * 2 + (playback.active ? 1 : 0), playback.time, playback.key,
                            playback.alpha, sample.frame, sample.next, Int(sample.fraction * 4096), clock.origin,
                            aim, top,
                        ] {
                            check = check &* 31 &+ UInt32(truncatingIfNeeded: value)
                        }
                        count += 1
                    }
                }
                #expect(check == expected[index], "Stalker playback, \(motion), active \(active), \(hz) Hz")
                index += 1
            }
        }
    }
    #expect(count == 90480)
}
