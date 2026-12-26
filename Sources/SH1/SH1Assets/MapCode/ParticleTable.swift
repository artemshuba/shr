/// `particleBuffer` of a map: where its particles are and what they do.
struct ParticleTable {
    private typealias Header = ConsoleLayout.Header
    private typealias Particle = ConsoleLayout.Particle

    /// Those of `e_ParticleType` that SHR leaves to the functions of the map. It has blood, fire, glass and drool itself.
    enum Kind: UInt8, CaseIterable {
        /// A fume that has not risen yet.
        case waitingFume = 13
        case fume = 14
        /// The picture that floats on running water, ParticleType_Water.
        case water = 27
        /// What water throws up where it falls.
        case splash = 28
        /// The round light of ``ConsoleLayout/Particle/glow``.
        case glow = 31
        /// ParticleType_Ufo
        case light = 35

        /// The place of its function in the header of the map. Nil for one that the main program draws.
        var place: Int? {
            switch self {
            case .waitingFume: Header.waitFume
            case .fume: Header.drawFume
            case .water: Header.drawWater
            case .splash: Header.drawSplash
            case .glow: nil
            case .light: Header.drawLight
            }
        }

        /// Nil for one that does not draw.
        var sheet: ParticleSheets.Sheet? {
            switch self {
            case .waitingFume: nil
            case .fume: .fumes
            case .water, .splash: .drops
            case .glow: .glow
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

    func isInUse(in memory: ConsoleMemory) -> Bool {
        memory.word(Particle.flags) & Particle.waterRuns != 0
            || (0..<count).contains { kind(of: $0, in: memory) != nil }
    }

    /// The first free row from the one after the last that was taken.
    func freeSlot(in memory: ConsoleMemory) -> Int? {
        let next = memory.signedWord(Particle.next)
        return (0..<count).lazy.map { (next + $0) % count }
            .first { memory.byte(row($0) &+ Particle.kind) == 0 }
    }
}
