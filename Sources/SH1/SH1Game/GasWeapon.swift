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

    /// - Returns: Whether the running motor makes the controller shake.
    @discardableResult
    mutating func advance(_ delta: Int, weapon: Weapon, attackID: Int) -> Bool {
        guard delta > 0 else { return false }

        remaining = max(0, remaining - delta)
        // The controller tests the exact tap ID. During a saw hold
        // or follow-up only the Q12 clock advances.
        guard attackID == 2 || attackID == 5 else { return false }

        let runs = powered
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
        return runs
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
            active.append(GasVoice(channel: channel, mix: mix, pitchChange: channel == .drill ? 2 * pitch : 0))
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

        func effect(in item: Armament) -> SoundEffect? {
            switch self {
            case .contact: item.impact
            case .pull: item.starter
            case .saw, .drill: item.attack
            }
        }
    }

    package let channel: Channel
    package let mix: CombatMix
    /// Sd_SfxAttributesUpdate adds twice the signed change to the pitch of the voice.
    let pitchChange: Int
}
