/// The vibration of the controller, `Vibration_Update` of bodyprog/vibration.c.
///
/// Scripts that run together do not add up: each motor follows the strongest one.
package struct Vibration: Equatable, Sendable {
    /// A script to begin, with its strength.
    struct Request: Equatable, Sendable {
        let script: VibrationScript
        var strength = Vibration.usualStrength
    }

    private struct Effect: Equatable, Sendable {
        let script: VibrationScript
        let strength: Int
        /// Ticks since it began.
        var time = 0
        /// Whether only the silence after its wave is left.
        var isSilent = false
    }

    /// Leaves the levels of a script as they are.
    static let usualStrength = 128
    /// PAL: six ticks for each of the fifty pictures a second.
    private static let ticksPerSecond = 300
    /// `kpadEffects`. The game drops what comes on top.
    private static let capacity = 16
    private static let rawPerSecond = 4096

    package private(set) var motors = MotorLevels.off
    private var effects = [Effect]()
    /// What is left of the last tick, in raw time times ``ticksPerSecond``.
    private var remainder = 0

    package init() {}

    mutating func play(_ request: Request) {
        let script = request.script
        if script == .clearAll {
            effects.removeAll()
            return
        }
        let isOn = !script.stacks && effects.contains { $0.script.group == script.group }
        guard !isOn, effects.count < Self.capacity else { return }

        effects.append(Effect(script: script, strength: request.strength & 0xff))
    }

    /// One update. What has begun since the last one shows from its first sample on.
    mutating func advance(raw: Int) {
        let time = remainder + raw * Self.ticksPerSecond
        remainder = time % Self.rawPerSecond

        var small = 0, large = 0
        for effect in effects where !effect.isSilent {
            let output = effect.script.wave?.output(at: effect.time, strength: effect.strength)
            if effect.script.wave?.motor == .small {
                small = max(small, output ?? 0)
            } else {
                large = max(large, output.map { $0 >> 24 } ?? effect.strength)
            }
        }
        motors = MotorLevels(isSmallOn: small > 0, large: large)
        effects = effects.compactMap { Self.advance($0, by: time / Self.rawPerSecond) }
    }

    /// `VibScriptIdx_Pause`. The scripts wait, and the motors stand still.
    mutating func pause() { motors = .off }

    private static func advance(_ effect: Effect, by ticks: Int) -> Effect? {
        guard let wave = effect.script.wave else { return nil }
        guard !effect.isSilent else { return effect }

        var next = effect
        next.time += ticks
        guard next.time >= wave.duration else { return next }

        next.isSilent = true
        return effect.script.staysSilent ? next : nil
    }
}

extension Vibration.Request {
    /// What the scripts for a hit on Harry, his fall, a hold and the rumbles of the scenes run at.
    private static let firm = 160
    /// Vibration_DamageRumble: the damage in points that the strength grows between, and a step of it.
    private static let lightDamage = 5 * 4096, heavyDamage = 25 * 4096
    private static let lightBlow = 100, heavyBlow = 200, blowStep = 25

    /// Vibration_LandingRumble and Vibration_StumbleRumble.
    static let stumble = Self(script: .stumble, strength: firm)
    /// Vibration_EnemyGrabRumble and Vibration_Rumble.
    static let rumble = Self(script: .rumble, strength: firm)

    /// Vibration_DamageRumble
    ///
    /// - Parameter damage: Q12
    static func damage(_ damage: Int) -> Self {
        let strength =
            switch damage {
            case ..<lightDamage: lightBlow
            case (heavyDamage + 1)...: heavyBlow
            default: (damage + 15 * 4096) / lightDamage * blowStep
            }
        return Self(script: .damage, strength: strength)
    }
}
