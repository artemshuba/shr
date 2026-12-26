import Foundation
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// JACK's sixteen joints over ten seconds. Times are Q12 seconds.
///
/// EUR romper.c 1255–1392 with chara/anim.c 71–202 and view/vw_calc.c
/// 264–396 at ae9ba34, built like the host reference of DamageReplay with the
/// PAL JACK.ANM. Math_RotMatrixZxyNegGte is translated from libkmath.s and
/// MulMatrix2 from its GTE products, both with a rounded host sine. The hash
/// takes the twelve numbers of every joint's world matrix on each update,
/// then the twist, the position and the seed. Seed 1514, level ground. The
/// sweep connects at once in a hold. Sound, blood and hulls are left out.
private struct JointReplay {
    static let cases = [
        Self(harry: [9000, 20000], walk: [-6000, 0]),
        Self(harry: [2000, -15000]),
        Self(harry: [3000, 14000], walk: [5000, 0], calm: false),
        Self(jumping: true, harry: [0, 3000], free: 20000),
        Self(harry: [-7000, 20000], walk: [4000, 0], hits: [(4000, 120), (9000, 60)]),
        Self(harry: [5000, 20000], hits: [(1, 380), (14000, 1000)], aimed: 24000),
        Self(harry: [6000, 12000], walled: true),
    ]

    /// On top of Harry from the first contact, with a hold until `free`.
    var jumping = false
    /// Harry's native X/Z and his Q12 speed.
    var harry: SIMD2<Int>
    var walk = SIMD2<Int>.zero
    /// Harry is protected, so JACK never jumps.
    var calm = true
    var free = 0
    var hits: [(at: Int, points: Int)] = []
    var aimed = 0
    /// Every ray is blocked. JACK creeps.
    var walled = false

    func run(hz: Int, assets: RomperAssets) -> (check: UInt32, twisted: Bool) {
        var random = CombatRandom()
        var health = RomperHealth(.normal, random: &random)
        var jack = start(assets)
        var p = SIMD3(0, jumping ? -300 : 0, 0), phase = 0, next = 0
        var check: UInt32 = 0, twisted = false
        func note(_ v: Int) { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }

        for tick in 0..<(hz * 10) {
            let now = tick * 4096 / hz, dt = ((tick + 1) * 4096) / hz - now
            phase += 25
            let poll = phase >= hz
            if poll { phase -= hz }
            while next < hits.count && now + 1 >= hits[next].at {
                health.hit(hits[next].points * 4096)
                next += 1
            }

            let point = SIMD3(harry.x + ((walk.x * now) >> 12), 0, harry.y + ((walk.y * now) >> 12))
            let view = RomperView(
                player: RomperTarget(point: point), noise: 0, difficulty: .normal,
                canLeap: !calm, step: CombatStep(delta: dt, control: poll ? 164 : 0))
            health.receive(&jack, player: [point.x, point.z], difficulty: .normal)
            switch jack.control {
            case .leap:
                let grab = jack.leap(from: p, to: view.player, delta: dt)
                if grab != nil && jumping { jack.catchPlayer(from: p, player: view.player) { $0 } }
            case .recoil: jack.recoil(delta: dt, assets: assets)
            case .tumble: health.tumble(&jack, delta: dt, assets: assets, difficulty: .normal, random: &random)
            case .retire: health.retire(&jack, at: p, targeted: now < aimed, random: &random) { _, _, _, _ in }
            case .pin: _ = jack.pin(at: p, holding: now < free, delta: dt, random: &random)
            case .release: if poll { jack.release(random: &random) }
            default:
                jack.pursue(view, from: p, probe: Rays(blocked: walled), assets: assets, random: &random) { walled }
            }

            let move = CombatMove(offset: jack.travel(delta: dt, gravity: (dt * 40141) >> 12), height: 0, material: 1)
            p = jack.integrate(at: p, move: move, playerHeight: 0, delta: dt)
            jack.animate(delta: dt, assets: assets)

            for bone in Romper.pose(jack, at: p, assets: assets).bones {
                for (row, offset) in [(bone.x, bone.offset.x), (bone.y, bone.offset.y), (bone.z, bone.offset.z)] {
                    for v in [row.x, row.y, row.z, offset] { note(v) }
                }
            }
            for v in [jack.twist, p.x, p.z, Int(random.seed)] { note(v) }
            twisted = twisted || jack.twist != 0
        }
        return (check, twisted)
    }

    private func start(_ assets: RomperAssets) -> RomperControl {
        var jack = RomperControl(yaw: 0, assets: assets)
        if jumping {
            jack.control = .leap
            jack.clock = RomperPlayback(.leap, tracks: assets.tracks, key: 3)
            jack.speed = 6000
            jack.locked = true
            jack.cooldown = true
        } else if walled {
            jack.control = .creep
            jack.clock = RomperPlayback(.creep, tracks: assets.tracks, key: 131)
            jack.speed = 0
        } else {
            jack.control = .chase
            jack.clock = RomperPlayback(.run, tracks: assets.tracks, key: 117)
            jack.speed = 5000
        }
        return jack
    }
}

private struct Rays: PursuitProbe {
    let blocked: Bool

    func blocked(_ step: SIMD2<Int>) -> Bool { blocked }
    func wall(before player: SIMD2<Int>) -> Bool { blocked }
}

@Test(.needsDisc)
func combatRomperPose() throws {
    let assets = try RomperAssets(TestDisc.library())
    let expected: [Int: [UInt32]] = [
        25: [
            0x579dbb74, 0xf82701cd, 0x8ea4effd, 0x5fc2fa6d, 0x6d94204b, 0x5dcdbcba, 0x00e4b28d,
        ],
        120: [
            0x99c4a5cf, 0x71b10d4b, 0x9bf9763c, 0x712e8194, 0x71a2a660, 0x0866bb36, 0x7a318d97,
        ],
    ]
    for hz in [25, 120] {
        let checks = try #require(expected[hz])
        for (i, q) in JointReplay.cases.enumerated() {
            let result = q.run(hz: hz, assets: assets)
            #expect(result.check == checks[i], "Path \(i) at \(hz) Hz")
            #expect(result.twisted == (i < 5), "Path \(i) at \(hz) Hz")
        }
    }
}

/// Harry's joints at one moment of a hold, native Q8.
private struct PinnedKey {
    let first, second, alpha: Int
    let joints: [SIMD3<Float>]

    // The same C build with the HB_BASE.ANM skeleton and HB_M2S02.ANM from
    // key 676. Harry stands at (12000, 0, -7000) Q12 with yaw 1300.
    static let samples = [
        PinnedKey(
            first: 805, second: 806, alpha: 1300,
            joints: [
                [750, 0, -438], [750, -277, -438], [753, -388, -440], [755, -356, -441], [771, -358, -406],
                [763, -312, -390], [789, -269, -393], [755, -356, -441], [738, -357, -477], [726, -309, -482],
                [735, -251, -496], [750, -277, -438], [760, -234, -428], [783, -150, -429], [760, -54, -407],
                [745, -235, -456], [755, -148, -470], [731, -48, -460],
            ]),
        PinnedKey(
            first: 818, second: 819, alpha: 2048,
            joints: [
                [750, 0, -438], [753, -27, -431], [651, -44, -391], [680, -42, -402], [686, -42, -363],
                [729, -16, -363], [790, -22, -365], [680, -42, -402], [652, -46, -431], [655, -20, -474],
                [697, -7, -518], [753, -27, -431], [798, -34, -439], [880, -63, -460], [978, -93, -494],
                [782, -34, -467], [843, -63, -527], [925, -62, -598],
            ]),
        PinnedKey(
            first: 860, second: 861, alpha: 3000,
            joints: [
                [750, 0, -438], [753, -27, -431], [693, -109, -384], [711, -88, -399], [736, -98, -371],
                [732, -51, -355], [771, -5, -346], [711, -88, -399], [681, -100, -422], [651, -64, -441],
                [648, -21, -486], [753, -27, -431], [798, -34, -439], [880, -51, -474], [977, -25, -516],
                [782, -33, -467], [836, -78, -524], [904, 2, -553],
            ]),
        PinnedKey(
            first: 901, second: 902, alpha: 0,
            joints: [
                [750, 0, -438], [753, -27, -431], [645, -24, -403], [676, -28, -411], [677, -27, -372],
                [726, -18, -369], [787, -26, -361], [676, -28, -411], [651, -29, -443], [666, -9, -487],
                [713, -12, -528], [753, -27, -431], [799, -27, -436], [888, -30, -450], [993, -20, -481],
                [785, -28, -464], [857, -27, -518], [940, -19, -588],
            ]),
        PinnedKey(
            first: 833, second: 834, alpha: 500,
            joints: [
                [750, 0, -438], [750, -28, -438], [852, -26, -483], [822, -24, -470], [840, -22, -436],
                [826, -55, -400], [808, -19, -354], [822, -24, -470], [808, -33, -506], [761, -52, -496],
                [710, -16, -497], [750, -28, -438], [716, -24, -407], [642, -18, -356], [548, -26, -300],
                [703, -24, -436], [613, -20, -421], [510, -23, -384],
            ]),
        PinnedKey(
            first: 880, second: 881, alpha: 4000,
            joints: [
                [750, 0, -438], [750, -27, -438], [843, -77, -475], [817, -60, -465], [832, -56, -429],
                [806, -67, -387], [810, -27, -340], [817, -60, -465], [797, -62, -500], [790, -18, -523],
                [850, -16, -537], [750, -27, -438], [716, -23, -407], [645, -1, -356], [553, 15, -300],
                [703, -24, -436], [617, -2, -421], [517, 18, -383],
            ]),
    ]
}

/// The renderer keeps Harry's joints in floating point and his root at
/// HeroStance.originHeight. The original lifts it by 255/256 m from HB_BASE,
/// so Harry is drawn 2.6 cm lower under a JACK at the exact height.
@Test(.needsDisc)
func combatRomperPinPose() throws {
    let assets = try TestDisc.combatAssets()
    let origin = SIMD3<Float>(12000, 0, 7000) / 4096, yaw = Float(1300) * .pi / 2048
    let turn = simd_float3x3(rows: [[cos(yaw), 0, -sin(yaw)], [0, 1, 0], [sin(yaw), 0, cos(yaw)]])
    let lift = SIMD3<Float>(0, HeroStance.originHeight, 0)
    let lowered = SIMD3<Float>(0, HeroStance.originHeight - 255.0 / 256, 0)

    func depth(_ joint: Int) -> Int {
        joint == 0 ? 0 : 1 + depth(assets.hero.motion.joints[joint].parent)
    }

    for key in PinnedKey.samples {
        let sample = PoseSample(frame: key.first, next: key.second, fraction: Float(key.alpha) / 4096)
        let pose = try #require(
            assets[.handgun].pose(
                hero: assets.hero, locomotion: sample, from: nil, blend: 1, upper: nil, weight: 0, pitch: 0,
                mapBank: assets.bank(.pinned)))
        try #require(pose.joints.count == key.joints.count)
        for (i, joint) in pose.joints.enumerated() where i > 0 {
            let shown = origin + lift + turn * SIMD3(joint.columns.3.x, joint.columns.3.y, joint.columns.3.z)
            let native = key.joints[i] * [1, -1, -1] / 256
            // Every link of the chain drops the fraction of a native Q8 unit.
            let cut = (shown - native - lowered) * [256, -256, -256]
            let links = Float(depth(i))
            #expect(cut.min() > -0.01 && cut.max() < links, "Key \(key.first), joint \(i)")
        }
    }
}

/// vcMakeFarWatchTgtPos, EUR view/vc_main.c, compiled at ae9ba34 with the
/// CHARA_FILE_INFOS table. A street 512 Q12 units above zero, or none.
@Test func combatRomperCamera() {
    let subject = CameraSubject(position: .zero, yaw: 0, speed: 0, turnRate: 0, heading: 0)
    // Q12 height of a jump and whether there is a street, then the height
    // that the camera looks at for a Groaner and for JACK.
    let rows: [(Int, Bool, Float, Float)] = [
        (0, false, 2864, 3264), (3000, false, 5864, 6264), (0, true, 2864, 3776), (3000, true, 5864, 3776),
    ]
    for (jump, street, dog, jack) in rows {
        for (distance, ahead) in [(2000, 1638), (8000, 5130), (20000, 17085)] {
            for (anchor, expected) in [
                (CameraAnchor(lift: 179 * 16), dog), (CameraAnchor(lift: 204 * 16, floor: street ? -512 : nil), jack),
            ] {
                var tracker = CameraEnemy.Tracker()
                let enemy = tracker.update(center: .zero, elapsed: 164, aimedAt: nil, count: 1) { _ in
                    CameraEnemy.Actor(
                        position: SIMD3<Float>(Float(distance), Float(jump), 0) / 4096, health: 1, knockedDown: false,
                        anchor: anchor)
                }
                let at = enemy.map { $0.farWatch(from: subject, size: .wide) * 4096 }
                #expect(
                    at?.y == expected && at.map { abs($0.z) } == Float(ahead),
                    "\(jump) \(street) \(distance): \(at ?? .zero)")
            }
        }
    }
}
