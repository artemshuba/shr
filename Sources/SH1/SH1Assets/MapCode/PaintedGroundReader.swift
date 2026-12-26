import simd

/// Reads a ``PaintedGround`` from the packets that its function has left for the chip that draws.
///
/// The function projects a net of points and leaves packets for its cells, in the order of the cells.
struct PaintedGroundReader {
    /// `POLY_GT4`
    private enum Packet {
        static let code: UInt32 = 0x3c, codeMask: UInt32 = 0xfd
        /// From one corner to the next one, and what lies in a corner.
        static let step: UInt32 = 12, place: UInt32 = 8, texel: UInt32 = 12
        /// Both stand beside the texel of a corner: the palette of the first one, the page of the second one.
        static let palette: UInt32 = 14, page: UInt32 = 26
        /// The number of a page without the way in which it mixes with the picture.
        static let pageMask = 0x1f
    }

    /// The variables of the functions in the scratchpad.
    private enum Address {
        /// `field_18` of `s_func_800D2364` and `field_5C` of `s_func_800EC4B4`: what the points are counted from. Q8
        static let lightOrigin: UInt32 = 0x1f80_0018, groundOrigin: UInt32 = 0x1f80_005c
        /// `D_800D3C74`: the page of each layer.
        static let lightPages: UInt32 = 0x800d_5a64
        /// `g_LoadingScreenImg.clutY`: the line of the palette of the first stage.
        static let groundPalette: UInt32 = 0x800a_8c1e
    }

    /// The points along each side of the net.
    private static let side = 17
    /// The points that a layer of the light projects. It does the last but one twice.
    private static let lightPoints = 290
    /// The number of a palette has its column in the lowest bits.
    private static let columnBits = 6
    /// The last stage of the ground hides the one before.
    private static let lastStage = 4
    /// Q8 metres, and the level that keeps the color of a texture.
    private static let metre: Float = 256, neutral: Float = 128

    private let look: PaintedGround.Look
    private let memory: ConsoleMemory
    private let points: [GeometryEngine.Projection]

    /// - Parameter points: What the function has asked the GTE to project.
    init(_ look: PaintedGround.Look, points: [GeometryEngine.Projection], memory: ConsoleMemory) {
        self.look = look
        self.points = points
        self.memory = memory
    }

    /// Nil if the function has not drawn anything.
    func read() -> PaintedGround? {
        let layers = look == .light ? PaintedGroundSheet.lightLayers : 1
        let size = look == .light ? Self.lightPoints : Self.side * Self.side
        guard points.count >= layers * size else { return nil }

        let first = points.count - layers * size, cells = Self.side - 1
        var cell = 0, faces = [PaintedGround.Face]()
        for packet in packets {
            let places = (0..<4).map { place(of: $0, at: packet) }
            // A cell can have several packets, or none.
            for next in cell..<layers * cells * cells {
                let start = first + next / (cells * cells) * size
                let corner = start + next / cells % cells * Self.side + next % cells
                let own = [corner, corner + 1, corner + Self.side, corner + Self.side + 1].map { points[$0] }
                guard let face = face(packet, places: places, points: own) else { continue }

                faces.append(face)
                cell = next
                break
            }
        }
        // The chip draws those last that were left first.
        return faces.isEmpty ? nil : PaintedGround(look: look, faces: faces.reversed())
    }

    private var packets: [UInt32] {
        let end = memory.word(ConsoleLayout.Address.packetPointer)
        var packets = [UInt32](), address = ConsoleLayout.Address.packets
        while address < end {
            if memory.word(address &+ 4) >> 24 & Packet.codeMask == Packet.code { packets.append(address) }
            address &+= 4 * (memory.word(address) >> 24 + 1)
        }
        return packets
    }

    private func place(of corner: Int, at packet: UInt32) -> SIMD2<Int> {
        let address = packet &+ Packet.step * UInt32(corner) &+ Packet.place
        return [memory.signedHalf(address), memory.signedHalf(address &+ 2)]
    }

    /// Nil for a packet of another cell.
    private func face(
        _ packet: UInt32, places: [SIMD2<Int>], points: [GeometryEngine.Projection]
    ) -> PaintedGround.Face? {
        let own = places.compactMap { place in points.first { $0.place == place } }
        guard own.count == places.count, points.allSatisfy({ places.contains($0.place) }), let layer = layer(of: packet)
        else { return nil }

        let corners = own.enumerated().map { index, point in
            let address = packet &+ Packet.step * UInt32(index), texel = memory.half(address &+ Packet.texel)
            return PaintedGround.Corner(
                place: (origin + SIMD3<Float>(point.point) / Self.metre) * [1, -1, -1],
                texel: [Float(texel & 0xff), Float(Int(texel >> 8) + layer * PaintedGroundSheet.side)],
                light: Float(memory.byte(address &+ 4)) / Self.neutral)
        }
        return PaintedGround.Face(corners: corners, covers: look == .changing && layer == Self.lastStage)
    }

    /// Which picture of the sheet a packet shows.
    private func layer(of packet: UInt32) -> Int? {
        switch look {
        case .light:
            let page = Int(memory.half(packet &+ Packet.page)) & Packet.pageMask
            return (0..<PaintedGroundSheet.lightLayers).first {
                Int(memory.byte(Address.lightPages &+ UInt32($0))) == page
            }
        case .changing:
            let line = Int(memory.half(packet &+ Packet.palette)) >> Self.columnBits
            let stage = line - memory.signedHalf(Address.groundPalette)
            return (0...Self.lastStage).contains(stage) ? stage : nil
        }
    }

    /// Metres on the axes of the original.
    private var origin: SIMD3<Float> {
        let start = look == .light ? Address.lightOrigin : Address.groundOrigin
        let words = SIMD3(memory.signedWord(start), memory.signedWord(start &+ 4), memory.signedWord(start &+ 8))
        return SIMD3<Float>(words) / Self.metre
    }
}
