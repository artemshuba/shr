/// `particleBuffer` of a map: where its particles are and what they do.
struct ParticleTable {
    private typealias Header = ConsoleLayout.Header
    private typealias Particle = ConsoleLayout.Particle

    /// Those of `e_ParticleType` that SHR leaves to the functions of the map. It has blood and drool itself, and the
    /// fire of the boiler room, which is the only one with smoke and dark sparks.
    enum Kind: UInt8, CaseIterable {
        /// A flame, and what one of sixteen ends as.
        case flame = 8, spark = 11
        /// A flame that does not burn yet, or no more.
        case waitingFlame = 12
        /// A fume that has not risen yet.
        case waitingFume = 13
        case fume = 14
        /// A shard of glass, ParticleType_Glass0. No scene breaks more than one pane.
        case glass = 23
        /// The picture that floats on running water, ParticleType_Water.
        case water = 27
        /// What water throws up where it falls.
        case splash = 28
        /// The round light of ``ConsoleLayout/Particle/glow``.
        case glow = 31
        /// What shines on the water of the sewer where a key lies, ParticleType_32.
        case shine = 32
        /// ParticleType_Ufo
        case light = 35

        /// The place of its function in the header of the map. Nil for one that the main program draws.
        var place: Int? {
            switch self {
            case .flame: Header.drawFlame
            case .spark: Header.drawSpark
            case .waitingFlame, .glow: nil
            case .waitingFume: Header.waitFume
            case .fume: Header.drawFume
            case .glass: Header.drawGlass
            case .water: Header.drawWater
            case .splash: Header.drawSplash
            case .shine: Header.drawShine
            case .light: Header.drawLight
            }
        }

        var isFire: Bool { self == .flame || self == .spark || self == .waitingFlame }

        /// Nil for one that does not draw, and for the fire, which has a picture of its own.
        ///
        /// - Parameter subtracts: Whether the packet is taken out of the picture.
        func sheet(subtracts: Bool) -> ParticleSheets.Sheet? {
            switch self {
            case .flame, .spark, .waitingFlame, .waitingFume: nil
            case .fume: .fumes
            case .glass: .glass
            case .water, .splash: .drops
            case .glow: .glow
            case .shine: subtracts ? .stains : .puddle
            case .light: .lights
            }
        }
    }

    let start: UInt32
    let count: Int

    init(in memory: ConsoleMemory) {
        start = memory.word(Header.address(Header.particles))
        count = max(0, memory.signedHalf(Header.address(Header.particleCount)))
    }

    /// The function that moves and draws a kind of particle. Zero if the map has none.
    static func function(of kind: Kind, in memory: ConsoleMemory) -> UInt32 {
        kind.place.map { memory.word(Header.address($0)) } ?? Particle.drawGlow
    }

    func row(_ slot: Int) -> UInt32 { start &+ UInt32(slot) &* Particle.size }

    /// Nil for a free row, and for a particle that SHR does not leave to the map.
    func kind(of slot: Int, in memory: ConsoleMemory) -> Kind? {
        Kind(rawValue: memory.byte(row(slot) &+ Particle.kind))
    }

    /// func_8005E70C stops the fire and the water. It leaves the particles, except for those that SHR has itself.
    static func stop(in memory: inout ConsoleMemory) {
        memory.write(UInt8(0), at: Particle.flags)
    }

    static func isBurning(in memory: ConsoleMemory) -> Bool {
        memory.word(Particle.flags) & Particle.fireBurns != 0
    }

    /// Whether the light on the lighthouse is there, which has nothing to do with the particles.
    static func lighthouseShines(in memory: ConsoleMemory) -> Bool {
        memory.word(Particle.flags) & Particle.lighthouseShines != 0
    }

    func isInUse(in memory: ConsoleMemory) -> Bool {
        memory.word(Particle.flags) & (Particle.waterRuns | Particle.fireBurns) != 0
            || (0..<count).contains { kind(of: $0, in: memory) != nil }
    }

    /// The first free row from the one after the last that was taken.
    func freeSlot(in memory: ConsoleMemory) -> Int? {
        let next = memory.signedWord(Particle.next)
        return (0..<count).lazy.map { (next + $0) % count }
            .first { memory.byte(row($0) &+ Particle.kind) == 0 }
    }
}
