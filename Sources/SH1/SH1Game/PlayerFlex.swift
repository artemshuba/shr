import SH1Assets

/// Combat flex is sampled by the player controller. Angles use 4096 units
/// per turn. The ramp is a poll count times this poll's scaled rate.
struct PlayerFlex: Sendable {
    enum Phase { case raising, change, switching, aligning, locked, firing }
    private(set) var pitch = 0
    private(set) var yaw = 0
    /// The same angles in radians, for poses and grips.
    var pitchAngle: Float { Float(pitch) * .pi / 2048 }
    var yawAngle: Float { Float(yaw) * .pi / 2048 }
    private var polls = 0
    private var origin = 0
    private var immediate = false

    mutating func changeTarget() {
        origin = pitch
        polls = 0
    }

    // Player_UpperBodyMainUpdate writes field_100 before func_8007D090.
    // AimTargetLock clears the counter only at an active end key.
    mutating func aim(
        weapon: Weapon, phase: Phase, inclination: Int, direction: Int,
        body: Int, aligned: Bool, delta: Int
    ) {
        guard delta > 0 else { return }
        guard !weapon.isMelee else {
            self = PlayerFlex()
            return
        }
        switch phase {
        case .raising, .switching, .aligning:
            polls += 1
            if aligned { immediate = phase != .raising }
        case .locked: polls = 0
        case .change, .firing: break
        }
        let offset = direction - body
        let swivel = abs(offset) > 2048 ? offset - offset.signum() * 4096 : offset
        let bounded = polls > 0 || phase == .change
        (pitch, yaw) = Self.rotation(
            weapon, x: inclination - 1024, y: swivel,
            poll: bounded ? polls : nil, from: origin,
            immediate: immediate, delta: delta)
    }

    static func rotation(
        _ weapon: Weapon, x: Int, y: Int, poll: Int?, from start: Int,
        immediate: Bool, delta: Int
    ) -> (Int, Int) {
        let (rate, delay) =
            switch weapon {
            case .handgun: (20, 2)
            case .rifle: (18, 6)
            case .shotgun: (26, 3)
            case .blaster: (30, 0)
            case .pipe, .knife, .hammer, .katana, .axe, .chainsaw, .drill: (12, 6)
            }
        let wait = immediate ? 0 : delay
        var pitch = x, yaw = y
        if let n = poll {
            if start != 0 {
                let step = n * (delta * (rate + n) / 136)
                pitch = min(start + step, max(start - step, pitch))
            } else {
                let count = max(0, n + 1 - wait)
                let step = count * (delta * (rate + 2 * count + 4) / 136)
                pitch = min(step, max(-step, pitch))
                yaw = min(step, max(-step, yaw))
            }
        }
        return (min(640, max(-640, pitch)), min(384, max(-384, yaw)))
    }

    mutating func lower(delta: Int) {
        guard delta > 0 else { return }
        origin = 0
        polls = 0
        let step = delta * 24 / 136
        pitch -= pitch.signum() * 32
        pitch -= pitch.signum() * min(abs(pitch), step)
        yaw -= yaw.signum() * min(abs(yaw), step)
    }
}
