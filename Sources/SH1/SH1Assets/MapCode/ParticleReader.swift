import simd

/// Reads the packets that the particles of a map have left for the chip that draws.
///
/// A packet knows its corners only in whole pixels. The points behind them are still in the ``GeometryEngine``, so its
/// place in the world is exact.
struct ParticleReader {
    private typealias Particle = ConsoleLayout.Particle

    /// A `POLY_FT4` and a `POLY_GT4`, by the code of the packet.
    private enum Shape: UInt32 {
        case even = 0x2c, shaded = 0x3c

        /// Everything about a shape but whether it mixes with the picture.
        static let mask: UInt32 = 0xfd

        /// The words from one corner to the next one. Only a shaded one has a color for each.
        var step: UInt32 { self == .even ? 2 : 3 }
    }

    /// Q8 metres
    private static let metre: Float = 256

    private(set) var picture = ParticlePicture()

    /// Takes the packets from ``ConsoleLayout/Address/packets`` on.
    ///
    /// - Parameter points: What the function has asked the GTE to project. A picture that stands on the ground has a point
    ///   for each corner, and one that faces the camera a single point.
    mutating func read(
        _ sheet: ParticleSheets.Sheet, _ points: [GeometryEngine.Projection], from memory: ConsoleMemory
    ) {
        picture.packets += packets(points, from: memory).map { ParticlePicture.Packet(sheet: sheet, corners: $0) }
    }

    /// As ``read(_:_:from:)`` for the fire.
    mutating func readFire(isSpark: Bool, _ points: [GeometryEngine.Projection], from memory: ConsoleMemory) {
        picture.flames += packets(points, from: memory).map { ParticlePicture.Flame(isSpark: isSpark, corners: $0) }
    }

    /// The corners of every packet.
    private func packets(
        _ points: [GeometryEngine.Projection], from memory: ConsoleMemory
    ) -> [[ParticlePicture.Corner]] {
        let end = memory.word(ConsoleLayout.Address.packetPointer)
        var address = ConsoleLayout.Address.packets, count = 0, packets = [[ParticlePicture.Corner]]()
        while address < end {
            let words = memory.word(address) >> 24, code = memory.word(address &+ 4) >> 24
            defer { address &+= 4 * (words + 1) }
            guard let shape = Shape(rawValue: code & Shape.mask) else { continue }

            let single = points.indices.contains(count) ? points[count] : nil
            count += 1
            if let corners = corners(at: address, shape: shape, points: points, single: single, in: memory) {
                packets.append(corners)
            }
        }
        return packets
    }

    private func corners(
        at packet: UInt32, shape: Shape, points: [GeometryEngine.Projection], single: GeometryEngine.Projection?,
        in memory: ConsoleMemory
    ) -> [ParticlePicture.Corner]? {
        let addresses = (0..<4).map { packet &+ 4 &+ 4 * shape.step * UInt32($0) }
        let pixels = addresses.map { SIMD2(memory.signedHalf($0 &+ 4), memory.signedHalf($0 &+ 6)) }
        let first = points.indices.first { points[$0...].prefix(4).map(\.place) == pixels }
        guard first != nil || single != nil else { return nil }

        return addresses.enumerated().compactMap { index, address in
            guard let point = first.map({ points[$0 + index] }) ?? single else { return nil }

            let color = memory.word(shape == .shaded ? address : packet &+ 4), texel = memory.half(address &+ 8)
            return ParticlePicture.Corner(
                place: place(of: point, in: memory),
                offset: offset(pixels[index] &- point.place, at: point, in: memory),
                texel: [Float(texel & 0xff), Float(texel >> 8)],
                light: [Float(color & 0xff), Float(color >> 8 & 0xff), Float(color >> 16 & 0xff)])
        }
    }

    private func place(of point: GeometryEngine.Projection, in memory: ConsoleMemory) -> SIMD3<Float> {
        let origin = SIMD3(
            memory.signedWord(Particle.origin), memory.signedWord(Particle.origin &+ 4),
            memory.signedWord(Particle.origin &+ 8))
        return SIMD3<Float>(origin &+ point.point) / Self.metre * [1, -1, -1]
    }

    private func offset(
        _ pixels: SIMD2<Int>, at point: GeometryEngine.Projection, in memory: ConsoleMemory
    ) -> SIMD2<Float> {
        let distance = max(1, memory.signedWord(Particle.origin &+ Particle.screenDistance))
        let share = Float(point.depth) / Float(distance) / Self.metre
        return SIMD2<Float>(pixels) * share * [1, -1]
    }
}
