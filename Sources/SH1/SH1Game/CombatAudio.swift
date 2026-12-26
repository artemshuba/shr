import Foundation
import SHCore
import SH1Assets
import simd

/// One sound request, in simulation order. A displayed frame can
/// contain several player and NPC updates.
package struct CombatSound: Sendable, Equatable {
    package enum Sample: Sendable, Equatable {
        case attack(Weapon), reload(Weapon), empty(Weapon), impact(Weapon), cue(CombatCue), stop(CombatCue)

        var id: Int {
            switch self {
            case .attack(.chainsaw): 1301
            case .attack(.drill): 1303
            case .impact(.chainsaw), .impact(.drill): 1300
            case .attack(let w): w.fuelTones.map { 1293 + $0.swing } ?? w.gun?.shotSound ?? 0
            case .reload(let w): (w.gun?.shotSound ?? 0) + 1
            case .empty(let w): (w.gun?.shotSound ?? 0) + 2
            case .impact(.blaster): 0
            case .impact(let w): w.fuelTones.map { 1293 + $0.impact } ?? 1286
            case .cue(let cue), .stop(let cue): cue.id
            }
        }

        /// Tells sounds of different maps apart that share an SFX ID.
        var voiceID: Int {
            switch self {
            case .cue(let cue), .stop(let cue): cue.rawValue
            case .attack, .reload, .empty, .impact: id
            }
        }

        // EUR g_Vab_InfoTable.volumeMin for the selected banks.
        var trim: Int {
            switch id {
            case 1296, 1300, 1313, 1688, 1689: -50
            case 1299, 1312, 1318, 1320: -40
            case 1319, 1332, 1617, 1678, 1694: -60
            case 1680, 1681: -10
            case 1330, 1388, 1405, 1476, 1512, 1692: -80
            case 1331, 1383, 1413, 1472, 1509, 1516, 1579, 1580, 1584: -30
            case 1525, 1527, 1558, 1559, 1561, 1566, 1567, 1578, 1581, 1582, 1676, 1682, 1683: -20
            case 1557: -90
            default: 0
            }
        }
    }

    package let sample: Sample
    let position: SIMD3<Float>
    let gain: Int
    let pitch: Int?
    package let mix: CombatMix

    init(
        _ sample: Sample, at position: SIMD3<Float>, volume: Int, pitch: Int? = nil,
        player: SIMD3<Float>, camera: CameraPose
    ) {
        self.sample = sample
        self.position = position
        gain = volume
        self.pitch = pitch
        mix = CombatMix(
            source: position, volume: volume, pitch: pitch, trim: sample.trim,
            player: player, camera: camera, attenuate: sample != .cue(.breath) && sample != .cue(.splitKill))
    }
}

/// Values delivered to SdUtKeyOn, before the volumes of the bank.
package struct CombatMix: Equatable, Sendable {
    let volume, balance: Int
    package let left, right, fine: Int
    /// Where the sound is in the world. Nil for one that the original does not place there.
    package let source: SIMD3<Float>?
    package var isAudible: Bool { level > 0 }
    /// The volume before the balance, which lowers one side only.
    package var level: Int { max(left, right) }

    // Math_Pow2Neg, including the unusual entry at index one.
    static let curve: [Int] = [
        1, 0.9876, 0.9576, 0.9371, 0.917, 0.8973, 0.878, 0.8592,
        0.8406, 0.8228, 0.8052, 0.788, 0.771, 0.7544, 0.7383, 0.7225,
        0.7071, 0.692, 0.6771, 0.6626, 0.6482, 0.6343, 0.621, 0.6075,
        0.5945, 0.582, 0.5694, 0.5572, 0.5452, 0.5335, 0.522, 0.5108, 0.5,
    ].map { Int($0 * 4096) }

    init(volume: Int, balance: Int, left: Int, right: Int, fine: Int, source: SIMD3<Float>?) {
        self.volume = volume
        self.balance = balance
        self.left = left
        self.right = right
        self.fine = fine
        self.source = source
    }

    static func decay(_ x: Int) -> Int {
        let exponent = x >> 12
        if exponent >= 12 { return 0 }
        if exponent < -2 { return 16384 }
        let i = (x & 4095) >> 7
        let t = (x & 127) << 5
        let a = curve[i] >> exponent
        let b = curve[i + 1] >> exponent
        return ((a * (4096 - t)) >> 12) + ((b * t) >> 12)
    }

    private static func distance(_ v: SIMD3<Float>) -> Int {
        func square(_ n: Float) -> Int {
            let q = Int((n * 4096).rounded())
            return (q * q) >> 12
        }
        return CombatRoot.q12(square(v.x) + square(v.y) + square(v.z))
    }

    // Vc_StereoBalanceGet uses a Q6 offset, the full 3D direction and
    // the camera's right axis. Convert back to native Y/Z before shifting.
    static func pan(_ source: SIMD3<Float>, _ camera: CameraPose) -> Int {
        let offset = source - camera.position
        func q6(_ x: Float) -> Double { Double(Int((x * 4096).rounded()) >> 6) }
        let v = SIMD3(q6(offset.x), q6(-offset.y), q6(-offset.z))
        guard v != .zero else { return 0 }
        let d = simd_normalize(v) * 4096
        let right = CameraView(camera).right
        func q(_ x: Float) -> Int { Int((x * 4096).rounded()) }
        return min(127, max(-127, (q(right.x) * Int(d.x) + q(-right.y) * Int(d.y) + q(-right.z) * Int(d.z)) >> 17))
    }

    init(
        source: SIMD3<Float>, volume: Int, pitch: Int?, trim: Int, player: SIMD3<Float>,
        camera: CameraPose, mono: Bool = false, global: Int = 128, attenuate: Bool = true
    ) {
        self.source = source
        // Sfx_DistanceAttenuatedVolumeGet. The camera and the source
        // use different distance scales relative to the player.
        let eye = min(4096, Self.decay((Self.distance(camera.position - player) - 10240) / 10))
        let sound = Self.decay((Self.distance(source - player) - 24576) / 4)
        let attenuation = attenuate ? min(8192, (eye * sound) >> 12) : 4096
        self.volume = min(255, (min(255, max(0, volume)) * attenuation) >> 12)
        balance = mono ? 0 : Self.pan(source, camera)
        let level = 127 + trim
        let value = level - level * (255 - self.volume) / 255
        left = (max(0, value - ((value * max(0, balance)) >> 7)) * global) >> 7
        right = (max(0, value - ((value * max(0, -balance)) >> 7)) * global) >> 7
        // Sd_SfxWithPitchPlay adds a signed note offset plus a fractional
        // pitch. A zero pitch argument differs from calling Sd_SfxPlay.
        if let pitch {
            let p = Int(Int8(truncatingIfNeeded: pitch)) * 5
            fine = (p / 127) * 128 + (p > 0 ? p % 127 : 127 - abs(p) % 127)
        } else {
            fine = 0
        }
    }
}

/// sharedFunc_800E71E8_2_s00. A negative Q12 timer schedules the leap
/// sound. A positive one holds the current voice. Paws are independent.
struct GroanerVoice: Sendable {
    enum Motion { case running, jumping, other }
    enum Request { case jump, hit }
    private(set) var timer = 0
    private(set) var active: CombatCue?
    private var left = false
    private var right = false
    var firstFall = false

    mutating func update(
        delta: Int, request: Request?, motion: Motion, health: Int, prone: Bool,
        key: Int, speed: Int, limit: Int, random: inout CombatRandom,
        emit: (CombatCue, Int, Int?) -> Void
    ) {
        guard delta > 0 else { return }
        if timer > 0 {
            timer = max(0, timer - delta)
            if timer == 0 { active = nil }
        } else if timer < 0 {
            timer += delta
            if timer >= 0 {
                emit(.leap, 128, nil)
                timer = 8192
            }
        }
        if active != .hurt && request == .hit {
            timer = 4096
            active = .hurt
            emit(health > 0 && prone && !firstFall ? .hurt : .fall, 128, nil)
            firstFall = false
        } else if active != .hurt && active != .leap && request == .jump {
            timer = -1228
            active = .leap
        } else if active == nil && request == nil && health > 0 {
            if motion == .running {
                emit(.chase, 64, nil)
                timer = 2048 + random.rand16(.voice) % 409
                active = .chase
            } else if motion != .jumping && random.rand16(.voice) & 15 == 0 {
                emit(.growl, 32 + ((health / 280) >> 7), nil)
                timer = 19660 + random.rand16(.voice) % 13107
                active = .growl
            }
        }

        // Draw even in the absence of contacts. Both paws share the draw.
        let ratio = speed * 4096 / limit
        let gain = 64 + (ratio >> 6)
        let pitch = (ratio >> 7) + (random.rand16(.pitch) & 7)
        let a = (366...369).contains(key) || (375...381).contains(key)
        let b = (368...372).contains(key) || (391...396).contains(key)
        if a && !left { emit(.step, gain, pitch) }
        if b && !right { emit(.step, gain, pitch) }
        left = a
        right = b
    }
}
