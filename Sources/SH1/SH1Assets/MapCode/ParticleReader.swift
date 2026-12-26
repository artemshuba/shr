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

    /// A `POLY_G4` that mixes with the picture, and the words from one of its corners to the next one.
    private static let plainShape: UInt32 = 0x3a, plainStep: UInt32 = 2
    /// The bits of a texture page that tell how a packet mixes with the picture, and those of one that is taken out.
    private static let blendMask = 0x60, subtracts = 0x40
    /// Q8 metres
    private static let metre: Float = 256

    private(set) var picture = ParticlePicture()

    /// Takes the packets from ``ConsoleLayout/Address/packets`` on.
    ///
    /// - Parameters:
    ///   - kind: Of the particle that has left them.
    ///   - points: What the function has asked the GTE to project. A picture that stands on the ground has a point for
    ///     each corner, and one that faces the camera a single point.
    mutating func read(
        _ kind: ParticleTable.Kind, _ points: [GeometryEngine.Projection], from memory: ConsoleMemory
    ) {
        picture.packets += packets(points, from: memory).compactMap { subtracts, corners in
            kind.sheet(subtracts: subtracts).map {
                ParticlePicture.Packet(sheet: $0, subtracts: subtracts, corners: corners)
            }
        }
    }

    /// As ``read(_:_:from:)`` for the running water.
    mutating func readStream(_ points: [GeometryEngine.Projection], from memory: ConsoleMemory) {
        picture.packets += packets(points, from: memory).map {
            ParticlePicture.Packet(sheet: .stream, subtracts: $0.subtracts, corners: $0.corners)
        }
    }

    /// As ``read(_:_:from:)`` for the fire.
    mutating func readFire(isSpark: Bool, _ points: [GeometryEngine.Projection], from memory: ConsoleMemory) {
        picture.flames += packets(points, from: memory).map {
            ParticlePicture.Flame(isSpark: isSpark, corners: $0.corners)
        }
    }

    /// The faces of func_800D5EE8, a net of colors that hangs on one point.
    ///
    /// - Parameters:
    ///   - points: What the scene has asked the GTE to project. func_800D63DC begins with the point of the net.
    ///   - distance: From the eye to the screen, in pixels.
    static func spray(
        _ points: [GeometryEngine.Projection], distance: Int, from memory: ConsoleMemory
    ) -> [[ParticlePicture.Corner]] {
        guard let point = points.first(where: { $0.point == .zero }) else { return [] }

        let place = memory.vector(at: ConsoleLayout.Address.sprayPlace) * (4096 / metre) * [1, -1, -1]
        let end = memory.word(ConsoleLayout.Address.packetPointer)
        let share = Float(point.depth) / Float(max(1, distance)) / metre
        var address = ConsoleLayout.Address.packets, faces = [[ParticlePicture.Corner]]()
        while address < end {
            let packet = address &+ 4
            defer { address = packet &+ 4 * (memory.word(address) >> 24) }
            guard memory.word(packet) >> 24 == plainShape else { continue }

            faces.append(
                (0..<4).map { index in
                    let corner = packet &+ 4 * plainStep * UInt32(index), color = memory.word(corner)
                    let pixel = SIMD2(memory.signedHalf(corner &+ 4), memory.signedHalf(corner &+ 6))
                    return ParticlePicture.Corner(
                        place: place, offset: SIMD2<Float>(pixel &- point.place) * share * [1, -1], texel: .zero,
                        light: [Float(color & 0xff), Float(color >> 8 & 0xff), Float(color >> 16 & 0xff)])
                })
        }
        return faces
    }

    /// The corners of every packet, and whether it is taken out of the picture.
    private func packets(
        _ points: [GeometryEngine.Projection], from memory: ConsoleMemory
    ) -> [(subtracts: Bool, corners: [ParticlePicture.Corner])] {
        let end = memory.word(ConsoleLayout.Address.packetPointer)
        var address = ConsoleLayout.Address.packets, count = 0
        var packets = [(subtracts: Bool, corners: [ParticlePicture.Corner])]()
        while address < end {
            let words = memory.word(address) >> 24, code = memory.word(address &+ 4) >> 24
            defer { address &+= 4 * (words + 1) }
            guard let shape = Shape(rawValue: code & Shape.mask) else { continue }

            let single = points.indices.contains(count) ? points[count] : nil
            count += 1
            if let corners = corners(at: address, shape: shape, points: points, single: single, in: memory) {
                // The second corner has the page of the texture.
                let page = memory.half(address &+ 4 &+ 4 * shape.step &+ 10)
                packets.append((Int(page) & Self.blendMask == Self.subtracts, corners))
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
        // The packets of a grid share its points.
        let own = pixels.compactMap { pixel in points.first { $0.place == pixel } }
        guard first != nil || own.count == pixels.count || single != nil else { return nil }

        return addresses.enumerated().compactMap { index, address in
            let shared = own.count == pixels.count ? own[index] : nil
            guard let point = first.map({ points[$0 + index] }) ?? shared ?? single else { return nil }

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
