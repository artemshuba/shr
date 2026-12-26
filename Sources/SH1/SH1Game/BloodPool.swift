// func_800622B8 uses the animation status as a scatter table index.
// The argument isn't the downed actor's actual animation key.
enum BloodLayout: Int, Sendable, CaseIterable {
    typealias Emit = (BloodLayout, ParticlePoint, Int, inout CombatRandom) -> Void
    static func ignore(_: BloodLayout, _: ParticlePoint, _: Int, _: inout CombatRandom) {}

    case groanerFront = 5, groanerRight, groanerLeft, scratcher, air, creeperFront, creeperBack
    case romper = 13
    /// Under a puppet that went down on its knees first, and under one that fell over.
    case puppetKneeling = 14, puppetFallen
    case mumblerBack = 1, mumblerFront = 2, mumblerThrown = 12

    var source: BloodSource {
        switch self {
        case .groanerFront, .groanerRight, .groanerLeft: .groaner
        case .scratcher: .scratcher
        case .air: .air
        case .creeperFront, .creeperBack: .creeper
        case .romper: .romper
        case .mumblerBack, .mumblerFront, .mumblerThrown: .mumbler
        case .puppetKneeling, .puppetFallen: .puppet
        }
    }

    var size: Int {
        switch self {
        case .groanerFront, .groanerRight, .groanerLeft: 110
        case .scratcher: 58
        case .air: 80
        case .creeperFront, .creeperBack: 60
        case .romper: 94
        case .mumblerBack, .mumblerFront, .mumblerThrown: 72
        case .puppetKneeling, .puppetFallen: 100
        }
    }

    // D_800AE5CC, D_800AE5F0. Signed Q12 displacement on the actor's
    // local axes. Allocation walks each range in reverse order.
    var scatter: [(along: Int, start: Int, across: Int, left: Int)] {
        switch self {
        case .groanerFront: [(768, -848, 704, 192), (1760, -64, 480, -144)]
        case .groanerRight: [(832, 160, 864, -144), (1760, -1376, 352, -64)]
        case .groanerLeft: [(928, 112, 800, -752), (1952, -1552, 352, -272)]
        case .scratcher: [(3264, -624, 256, -16), (1216, 128, 448, -256), (1024, -704, 608, -352)]
        case .air: [(448, 3392, 384, 112), (1440, 496, 2866, -1328), (2720, -1360, 512, -240)]
        case .creeperFront: [(1440, -368, 352, -224)]
        case .creeperBack: [(1568, -896, 320, -208)]
        case .romper: [(1408, 384, 544, -528), (1408, -640, 544, -480)]
        case .mumblerBack: [(864, 192, 992, -624), (992, -992, 800, -432), (2496, -1712, 256, -32)]
        case .mumblerFront: [(352, 1504, 448, -464), (864, 240, 704, -592), (864, -656, 704, -448)]
        case .mumblerThrown: [(1568, 288, 576, -400), (2592, 144, 224, -144), (320, 2336, 224, -144)]
        case .puppetKneeling: [(768, 4832, 736, 240), (2784, 2912, 736, 528)]
        case .puppetFallen: [(2208, -4624, 672, 544), (768, -4704, 736, -656)]
        }
    }
}

extension CombatEffects {
    /// Particle type 3 belongs to a map slot until the model is unloaded.
    /// A dead enemy can stop taking hits while its model is still present.
    package struct Pool: Sendable, Equatable {
        /// The owner of a pool that a function of the map has put on the floor: particle type 4.
        private static let map = -1
        /// Q12 seconds until it has its size.
        private static let growth = 20480

        let slot, owner: Int
        /// Nil for a pool of the map.
        let layout: BloodLayout?
        let position: ParticlePoint
        let pattern: Int
        let palette: Int
        private(set) var limit: Int
        private(set) var time: Int
        private(set) var waiting = true
        private(set) var sample = 0
        private(set) var radius = 0
        package var isOfMap: Bool { owner == Self.map }

        init(
            slot: Int, owner: Int, layout: BloodLayout, position: ParticlePoint, pattern: Int, palette: Int = 0,
            limit: Int, time: Int
        ) {
            self.slot = slot
            self.owner = owner
            self.layout = layout
            self.position = position
            self.pattern = pattern
            self.palette = palette
            self.limit = limit
            self.time = time
        }

        /// A pool of the map, which nobody has to wait for.
        init(slot: Int, position: ParticlePoint, pattern: Int, palette: Int, limit: Int, isGrown: Bool) {
            self.slot = slot
            self.position = position
            self.pattern = pattern
            self.palette = palette
            self.limit = limit
            owner = Self.map
            layout = nil
            time = isGrown ? Self.growth : 0
            waiting = false
        }

        // func_80062708 tests the incoming age. Keep the extra hidden
        // tick at the end of the delay and the final dry-weather overshoot.
        mutating func advance(
            delta: Int, eye: SIMD2<Int>, rain: Bool,
            surface: (SIMD2<Int>) -> BloodSurface, random: inout CombatRandom
        ) -> Bool {
            if waiting {
                time += delta
                if time > 10240 {
                    waiting = false
                    time = 0
                }
                return false
            }
            sample = time
            if rain { time = min(45 * 4096, time + delta) } else if time < 20480 { time += delta }
            let x = position.x, z = position.z
            guard abs(eye.x - x) + abs(eye.y - z) <= 20 * 4096 else { return false }
            if sample >= 20480 {
                radius = limit
            } else {
                radius = sample * limit / 20480
                let d = (radius >> 1) << 4
                let offsets: [SIMD2<Int>] =
                    random.rand16(.poolProbe) & 1 != 0
                    ? [[-d, 0], [d, 0], [0, -d], [0, d]]
                    : [[-d, -d], [d, -d], [-d, d], [d, d]]
                var stopped = false
                for offset in offsets {
                    let floor = surface(SIMD2(x, z) &+ offset)
                    if !floor.acceptsBlood || abs(floor.height - position.y) > 614 { stopped = true }
                }
                if stopped {
                    limit = radius
                    time = 20480
                }
            }
            return radius > 1
        }

        package var intensity: Int { max(32, 160 - (max(0, sample - 20480) >> 10)) }

        // Five Q8 vertices per side. Rounding the step independently
        // leaves the far edge two units short for odd radii.
        package func vertex(_ x: Int, _ z: Int) -> SIMD3<Float> {
            let px = (position.x >> 4) - radius + (radius >> 1) * x
            let pz = (position.z >> 4) - radius + (radius >> 1) * z
            return SIMD3(Float(px), -Float(position.y >> 4), -Float(pz)) / 256
        }

        package func tile(_ x: Int, _ z: Int) -> CombatTile {
            CombatTile(
                kind: .stain, column: 28 + x, row: pattern * 4 + z,
                orientation: 0, intensity: intensity, palette: palette, side: 8)
        }
    }
}
