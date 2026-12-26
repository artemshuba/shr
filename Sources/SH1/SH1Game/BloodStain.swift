import SHCore

// Particle and collision positions use the same signed Q12 axes as IPD.
typealias ParticlePoint = SIMD3<Int>

extension ParticlePoint {
    init(particle point: SIMD3<Float>) {
        self.init(GroanerMovement.q(point.x), GroanerMovement.q(-point.y), GroanerMovement.q(-point.z))
    }

    var rendered: SIMD3<Float> { [Float(x) / 4096, -Float(y) / 4096, -Float(z) / 4096] }
}

struct BloodSurface {
    let height, material: Int

    // func_8005F680. The same three exclusions apply at spawn and
    // at every corner probe, even on a level piece of pavement.
    var acceptsBlood: Bool { material != 0 && material != 7 && material != 12 }
}

extension TownCollision {
    func bloodSurface(_ point: SIMD2<Int>) -> BloodSurface {
        let sample = streetSurface(point)
        return BloodSurface(height: sample.height, material: sample.material)
    }
}

// Combat_HitApply supplies the character type to both spray and
// falling drops.
package enum BloodSource: Int, Sendable {
    case harry = 1, air = 2, mumbler = 3, stalker = 4, creeper = 5, groaner = 6, splitHead = 7, scratcher = 8, romper =
        9
    case twinfeeler = 10, puppet, bloodsucker
    /// Combat_HitApply gives the Floatstinger the blood of the Twinfeeler, but its particles lie closer to the camera.
    case floatstinger
    /// Cybil bleeds as Harry does.
    case monsterCybil
    /// Both bosses of the last room have blood of the default kind.
    case monsterIncubator, incubus

    /// The palette with the original color.
    private var palette: Int {
        switch self {
        case .harry, .groaner, .splitHead, .air, .romper, .mumbler, .puppet, .monsterCybil, .monsterIncubator, .incubus:
            0
        case .creeper, .scratcher, .bloodsucker: 6
        case .twinfeeler, .floatstinger: 7
        case .stalker: 9
        }
    }

    /// func_8005F55C: the options change only the color of red blood.
    func palette(in color: GameOptions.BloodColor) -> Int {
        guard palette == 0 else { return palette }

        return switch color {
        case .normal: 0
        case .green: 6
        case .violet: 7
        case .black: 4
        }
    }

    /// Combat_HitApply lets a Bloodsucker bleed least, whatever hits it.
    func size(ofHit size: Int) -> Int { self == .bloodsucker ? 1 : size }
}

extension CombatEffects {
    struct View {
        let eye, focus: SIMD2<Int>

        init(_ camera: CameraPose) {
            let at = ParticlePoint(particle: camera.position)
            eye = [at.x, at.z]
            let yaw = Int((camera.yaw * 2048 / .pi).rounded())
            let pitch = Int((camera.pitch * 2048 / .pi).rounded())
            let horizontal = CombatAngles.sine(pitch + 1024)
            let x = (horizontal * CombatAngles.sine(yaw)) >> 12
            let z = (horizontal * CombatAngles.sine(yaw + 1024)) >> 12
            focus = eye &+ SIMD2(x * 2, z * 2)
        }
    }

    struct Drop: Sendable {
        var position: ParticlePoint
        var velocity: Int
        let floor, pattern, size, anchor: Int
        var blood: BloodSource = .harry
        var palette = 0

        // func_800611C0 adds the velocity directly once per poll. A
        // landing exactly on the plane still spends a poll in the air.
        mutating func landed(gravity: Int) -> Bool {
            velocity = min(8192, velocity + (gravity >> 2))
            position.y += velocity
            guard position.y > floor else { return false }
            position.y = floor
            return true
        }

        func supported(_ surface: (SIMD2<Int>) -> BloodSurface) -> Bool {
            let x = position.x, z = position.z, r = size << 5
            let samples = [surface([x + r, z]), surface([x - r, z]), surface([x, z + r]), surface([x, z - r])]
            return samples.allSatisfy { $0.acceptsBlood && floor - $0.height >= -819 }
        }
    }

    package struct Stain: Sendable, Equatable {
        enum Phase: Sendable { case growing, settled, retiring }
        let slot: Int
        let blood: BloodSource
        let palette: Int
        let position: ParticlePoint
        package let pattern: Int
        let size: Int
        var time: Int
        var phase: Phase = .growing
        private(set) var sample = 0
        private var strength = 128
        package private(set) var intensity = 0

        init(
            slot: Int, position: ParticlePoint, pattern: Int, size: Int, time: Int, blood: BloodSource = .harry,
            palette: Int = 0
        ) {
            self.blood = blood
            self.palette = palette
            self.slot = slot
            self.position = position
            self.pattern = pattern
            self.size = size
            self.time = time
            sample = time
        }

        package var point: SIMD3<Float> { position.rendered }
        package var column: Int { pattern & 8 == 0 ? 1 : 0 }
        package var row: Int { phase == .retiring ? 7 : min(7, sample / 408) }
        package var radius: Float {
            let full = size << 5
            let r = phase == .retiring ? full : min(full, sample * size * 16 / 816)
            return Float(r) / 4096
        }

        func distance(from focus: SIMD2<Int>) -> Int {
            let x = abs(focus.x - position.x), z = abs(focus.y - position.z)
            return max(x, z) + (min(x, z) >> 1)
        }

        mutating func retire() {
            phase = .retiring
            time = 0
        }

        enum Result { case remove, hidden, draw }

        // Animation samples the incoming time. Both phase changes use
        // strict comparisons. The weather timer continues out of view.
        mutating func advance(delta: Int, rain: Bool, eye: SIMD2<Int>) -> Result {
            sample = time
            if phase == .settled {
                if rain { time = min(50 * 4096, time + delta) }
                sample = 3264
            } else {
                time += delta
                if time > 3264 {
                    guard phase == .growing else { return .remove }
                    time = 3264
                    phase = .settled
                    strength = 128
                }
            }
            guard abs(eye.x - position.x) + abs(eye.y - position.z) <= 20 * 4096 else {
                return phase == .retiring ? .remove : .hidden
            }
            switch phase {
            case .growing:
                intensity = max(128, 255 - sample * 16 / 204)
            case .settled:
                if rain { strength = max(32, 128 - (time - 3264) * 128 / 204800) }
                intensity = strength
            case .retiring:
                intensity = max(0, strength - sample * 8 / 204)
            }
            return .draw
        }
    }
}
