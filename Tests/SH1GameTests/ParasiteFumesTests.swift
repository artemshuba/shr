import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The smoke of the parasite next to the functions of the disc that move it: `func_800E7944`,
/// `sharedFunc_800CBA38_1_s01` and `sharedFunc_800CBB30_1_s01` of MAP6_S04.
@Suite(.needsDisc)
struct ParasiteFumesTests {
    /// Addresses in MAP6_S04.BIN and SLES-01514.
    private enum Address {
        static let control: UInt32 = 0x800e_9640, wait: UInt32 = 0x800c_e724, rise: UInt32 = 0x800c_e81c
        /// `sharedData_800DEE50_1_s01` and the fields of it that env_effects.c changes.
        static let state: UInt32 = 0x800e_f12c, thinning = state + 14, thinness = state + 16, thickTime = state + 28
        static let particles: UInt32 = 0x800e_d88c, particleSize: UInt32 = 20
        /// The place in the matrix of the joint, as Vw_CoordHierarchyMatrixCompute leaves it for the control, in Q8.
        static let joint: UInt32 = 0x1f80_0014
        /// Rng_Rand32 has it next to the global pointer, which is zero here.
        static let seed: UInt32 = 268
        /// Memory that nothing else uses, for a pointer to a polygon.
        static let polygon: UInt32 = 0x801f_0000
        /// Random numbers.
        static let randomNumbers: Range<UInt32> = 0x8001_2098..<0x8001_211c
    }

    private struct Disc {
        var machine: MapMachine
        /// `ratan2` with its table from the disc.
        private let angle: AngleTable

        init(seed: UInt32) throws {
            let library = try TestDisc.library(), map = MapName(6, 4)
            let code = try MapCode(
                overlay: library.file(map.file), program: library.program, executable: library.executable, map: map)
            machine = MapMachine(memory: code.memory, code: [code.range, Address.randomNumbers])
            angle = try TestDisc.combatAssets().angle
            machine.memory.write(seed, at: Address.seed)
            machine.memory.write(Address.polygon + 16, at: Address.polygon)
        }

        private mutating func call(_ function: UInt32, _ arguments: UInt32...) throws {
            try machine.run(function, arguments: arguments) { call, _ in
                switch call.function {
                // SquareRoot0 counts zeros with the geometry coprocessor, which the machine does not have.
                case .squareRoot: UInt32(CombatRoot.whole(call.number(0)))
                case .arcTangent: UInt32(bitPattern: Int32(angle(call.number(0), call.number(1))))
                default: MapCode.answer(to: call)
                }
            }
        }

        /// - Parameter point: Where the source is. The joint has it, since its turns are empty here.
        mutating func control(_ command: UInt32, at point: SIMD3<Int>) throws {
            for axis in 0..<3 {
                machine.memory.write(Int32(point[axis] >> 4), at: Address.joint + 4 * UInt32(axis))
            }
            try call(Address.control, command)
        }

        /// Particle_SystemUpdate in env_effects.c, as far as the smoke goes.
        mutating func update(delta: Int) throws {
            machine.memory.write(UInt32(delta), at: ConsoleLayout.Address.worldTime)
            let thickTime = machine.memory.signedWord(Address.thickTime)
            if thickTime > 0 {
                machine.memory.write(Int32(max(0, thickTime - delta)), at: Address.thickTime)
            } else {
                let step = (delta * machine.memory.signedHalf(Address.thinning)) >> 12
                let thinness = min(1024, machine.memory.signedHalf(Address.thinness) + step)
                machine.memory.write(Int16(thinness), at: Address.thinness)
            }
            for index in 0..<UInt32(ParasiteFumes.count) {
                switch machine.memory.byte(Address.particles + index * Address.particleSize + 10) {
                case 13: try call(Address.wait, index)
                case 14: try call(Address.rise, Address.polygon, index)
                default: break
                }
            }
        }

        /// The phase, the place, the picture and the age of a particle.
        func particle(_ index: Int) -> [Int] {
            let memory = machine.memory, place = Address.particles + UInt32(index) * Address.particleSize
            let phase = Int(memory.byte(place + 10))
            guard phase == 14 else { return phase == 0 ? [0] : [phase, memory.signedWord(place + 12)] }

            // The other bits of the word belong to somebody else.
            func way(_ word: UInt32) -> Int { Int(Int32(bitPattern: word << 14) >> 14) }
            return [
                phase, way(memory.word(place)), way(memory.word(place + 4)),
                memory.signedHalf(place + 8), Int(memory.byte(place + 11)), memory.signedWord(place + 12),
            ]
        }
    }

    private static func numbers(_ particle: ParasiteFumes.Particle) -> [Int] {
        switch particle.phase {
        case .empty: [0]
        case .waits: [13, particle.age]
        case .rises: [14, particle.x, particle.z, particle.y, particle.picture, particle.age]
        }
    }

    /// Eight seconds from Cybil, then from the parasite, and a while without a source until the last puff is gone.
    @Test(arguments: [1514, 77] as [UInt32])
    func smokeIsTheOneOnTheDisc(_ seed: UInt32) throws {
        var disc = try Disc(seed: seed), fumes = ParasiteFumes(), random = CombatRandom(seed: seed)
        let cybil = SIMD3(61440, -4800, 405_504), parasite = SIMD3(65248, -960, 412_224)
        try disc.control(0, at: cybil)
        fumes.start(at: cybil)

        var empty = 0
        for frame in 0..<700 where empty < ParasiteFumes.count {
            // The console draws from 20 to 30 pictures a second.
            let delta = [164, 137, 205][frame % 3], sway = SIMD3(frame % 7 * 16, frame % 5 * -16, frame % 3 * 16)
            let source: SIMD3<Int>? = frame <= 100 ? cybil &+ sway : frame < 230 ? parasite &+ sway : nil
            if frame == 100 {
                // The joints of the parasite are still empty while the scene asks for it the first time.
                try disc.control(1, at: source ?? cybil)
                try disc.control(2, at: .zero)
                fumes.move(to: .parasite)
            } else if let source {
                try disc.control(2, at: source)
            }
            try disc.update(delta: delta)
            fumes.update(CombatStep(delta: delta, control: delta, gravity: 0), at: source, random: &random)

            for index in 0..<ParasiteFumes.count {
                let mine = Self.numbers(fumes.particles[index]), theirs = disc.particle(index)
                try #require(mine == theirs, "frame \(frame), particle \(index)")
            }
            empty = fumes.particles.count { $0.phase == .empty }
        }
        #expect(empty == ParasiteFumes.count && disc.machine.memory.word(Address.seed) == random.seed)
    }

    /// `func_800E7944(3)`
    @Test func smokeEndsAtOnce() {
        var fumes = ParasiteFumes(), random = CombatRandom()
        fumes.start(at: .zero)
        for _ in 0..<200 {
            fumes.update(CombatStep(delta: 164, control: 164, gravity: 0), at: .zero, random: &random)
        }
        #expect(fumes.puffs.count > 10 && fumes.puffs.allSatisfy { (1...64).contains($0.intensity) && $0.radius > 0 })
        fumes.stop()
        #expect(fumes.puffs.isEmpty && !fumes.isOn)
    }
}
