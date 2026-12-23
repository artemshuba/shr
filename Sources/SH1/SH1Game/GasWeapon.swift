import SHCore
import SH1Assets

/// Game_GasWeaponSfxUpdate and Combat_GasWeaponSfxUpdate. The engine
/// level is also gameplay state: it changes the slash window and damage.
/// A cold practice equip starts silent. Only the pull can start the motor.
struct GasWeapon: Sendable {
    private static let threshold = 256 << 12
    private(set) var remaining = 0
    private(set) var engine = 0
    private(set) var drill = 0
    private(set) var contact = 0
    private(set) var pitch = 0
    private var volume = 0
    private var startingDrill = false
    var powered: Bool { remaining > 0 }
    var cutting: Bool { engine > Self.threshold }

    static func gain(_ level: Int) -> Int { max(0, (level - threshold) >> 12) }
    private static func level(_ gain: Int) -> Int { gain == 0 ? 0 : (256 + gain) << 12 }

    mutating func start(_ weapon: Weapon) {
        remaining = 60 * 4096
        pitch = 0
        volume = 32
        engine = Self.level(volume)
        contact = 0
        startingDrill = weapon == .drill
    }

    mutating func finishStart() {
        if startingDrill { drill = Self.level(volume) }
        startingDrill = false
    }

    // Player_ReceiveDamage issues Cancel only for a drill whose pull
    // has not reached StartEnd. The run channel then winds down normally.
    mutating func interrupt() {
        guard startingDrill else { return }
        remaining = 0
        engine = 0
        contact = 0
        startingDrill = false
    }

    mutating func touch() {
        if cutting { contact = Self.level(128) }
    }

    mutating func advance(_ delta: Int, weapon: Weapon, attackID: Int) {
        guard delta > 0 else { return }
        remaining = max(0, remaining - delta)
        // The controller tests the exact tap ID. During a saw hold
        // or follow-up only the Q12 clock advances.
        guard attackID == 2 || attackID == 5 else { return }
        if powered {
            engine = Self.level(volume)
            if weapon == .drill { drill = Self.level(volume) }
        } else if volume != 0 {
            volume = max(0, volume - max(1, delta / 68))
            pitch = volume - 32
            engine = 0
            if weapon == .drill { drill = Self.level(volume) }
            if volume == 0 { self = GasWeapon() }
        }
        // NO_VALUE fades the contact layer. Its muted tail retains
        // the voice until the level reaches zero.
        contact = max(0, contact - delta * 512)
    }
}

/// Combat_AttackUpdate. A continuous cut consumes animation time in
/// Q12, including the last partial interval. Rewinding a loop resets
/// the line history but retains the previous time for the first scale.
struct GasSlash: Sendable {
    struct Result {
        let scale, damage, shock: Int
        let hits: [MeleeSweep.Impact]

        func roll(aware: Bool, random: inout CombatRandom) -> Int {
            let amount = random.damageQ12(damage) * (aware ? 1 : 4)
            return (amount * scale) >> 12
        }
    }

    private var sweep = MeleeSweep()
    private(set) var checked = 0
    private(set) var finished = false
    private(set) var flags = 0
    /// Slots that already bled since the last PAL poll. Every contact of an
    /// update bleeds, and a higher rate makes more updates for the same damage.
    /// Blood waits for the next poll, which keeps near the original's amount.
    var bled = 0

    mutating func advance(
        _ attack: MeleeSweep.Attack, powered: Bool, time: Int, player: SIMD3<Float>,
        hand: SIMD3<Float>, tip: SIMD3<Float>, trace: CombatTrace
    ) -> Result? {
        let count = powered ? (attack.rawValue == 2 ? 13 : attack.rawValue == 15 ? 15 : 18) : attack.window.count - 1
        let start = powered ? 0 : attack.window.lowerBound * 4096
        let end = start + count * 4096
        if finished || time < checked { sweep = MeleeSweep() }
        checked = min(end, max(start, checked))
        guard time >= start else { return nil }
        let current = min(end, time)
        let scale = max(0, current - checked) / (count * MeleeSweep.steps)
        // Combat_HitApply 1252 compares the previous Q12 cursor
        // directly with whole keys. Keep the original mixed units.
        let inWindow = (attack.window.lowerBound..<attack.window.upperBound).contains(checked)
        let base = (inWindow ? attack.damage : 0) + (powered ? 200 : 0)
        let shock = (attack.shock * scale) >> 12
        let hits = sweep.slash(attack, shock: shock, player: player, hand: hand, tip: tip, trace: trace)
        // The Finished branch leaves the previous hit cursor in place.
        finished = time >= end
        if !finished { checked = current }
        for hit in hits { flags |= hit.mask }
        return Result(scale: scale, damage: base, shock: shock, hits: hits)
    }
}

extension GasWeapon {
    // Combat_GasWeaponSfxUpdate uses KeyOn only at zero -> live.
    // Send the current attributes even when a still allocated voice
    // has reached the muted tail of the decay.
    func voices(_ weapon: Weapon, player: SIMD3<Float>, camera: CameraPose) -> [GasVoice] {
        guard weapon.isGasPowered, engine != 0 || contact != 0 || drill != 0 else { return [] }
        var active: [GasVoice] = []
        func emit(_ channel: GasVoice.Channel, _ level: Int) {
            guard level > 0 else { return }
            let mix = CombatMix(
                source: player, volume: Self.gain(level), pitch: nil,
                trim: channel == .contact ? -50 : 0, player: player, camera: camera)
            active.append(GasVoice(channel: channel, mix: mix, pitchDelta: channel == .drill ? 2 * pitch : 0))
        }
        emit(weapon == .chainsaw ? .saw : .pull, engine)
        emit(.drill, drill)
        emit(.contact, contact)
        return active
    }
}

package struct GasVoice: Equatable, Sendable {
    package enum Channel: Int, CaseIterable, Sendable {
        case contact = 1300, saw, pull, drill

        package func tone(in item: Armament) -> MapSound? {
            switch self {
            case .contact: item.impactTone
            case .pull: item.starter
            case .saw, .drill: item.attackTone
            }
        }
    }

    package let channel: Channel
    package let mix: CombatMix
    let pitchDelta: Int

    // Sd_SfxAttributesUpdate supplies twice the signed pitch change
    // in SPU pitch units. The same change affects pitch and duration.
    package func rate(sampleRate: Int) -> Float {
        let base = max(1, (sampleRate * 4096 + 22050) / 44100)
        return Float(base + pitchDelta) / Float(base)
    }
}
