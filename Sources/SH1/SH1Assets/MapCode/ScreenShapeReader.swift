import simd

/// Reads the shapes without a picture that a function of the map has left for the chip.
struct ScreenShapeReader {
    /// `POLY_G4`, `TILE` and `DR_TPAGE` by the last byte of their first word.
    private enum Packet {
        static let square: UInt32 = 0x3a, tile: UInt32 = 0x62, mode: UInt32 = 0xe1
        static let firstCorner: UInt32 = 4, cornerSize: UInt32 = 8, point: UInt32 = 4
        static let tilePoint: UInt32 = 8, tileSize: UInt32 = 12
    }

    /// The bits of a texture page that tell how a shape mixes with the picture, and those of one that is taken out.
    private static let blendMask: UInt32 = 0x60, subtracts: UInt32 = 0x40
    /// What the functions put into the first places of the table covers everything. The very first one also has what the
    /// brightness screen adds, behind what a function has put there.
    private static let frontPlaces = 3

    let memory: ConsoleMemory

    /// In the order in which the chip draws them. Shapes that change nothing are left out.
    func read() -> [ScreenShape] {
        var shapes = [ScreenShape](), subtracts = false
        for entry in DrawingTable(memory: memory).world() {
            let word = memory.word(entry.address &+ Packet.firstCorner)
            switch word >> 24 {
            case Packet.mode: subtracts = word & Self.blendMask == Self.subtracts
            case Packet.square: add(square(at: entry.address), subtracts, entry.place, to: &shapes)
            case Packet.tile: add(tile(at: entry.address), subtracts, entry.place, to: &shapes)
            default: break
            }
        }
        return shapes
    }

    private func add(
        _ corners: [ScreenShape.Corner], _ subtracts: Bool, _ place: Int, to shapes: inout [ScreenShape]
    ) {
        guard corners.contains(where: { $0.color != .zero }) else { return }

        let depth = place < Self.frontPlaces ? 0 : Float(place) / DrawingTable.placesPerMetre
        shapes.append(ScreenShape(corners: corners, subtracts: subtracts, depth: depth, isLast: place == 0))
    }

    private func square(at packet: UInt32) -> [ScreenShape.Corner] {
        (0..<4 as Range<UInt32>).map { index in
            let corner = packet &+ Packet.firstCorner &+ index * Packet.cornerSize
            return ScreenShape.Corner(point: pair(at: corner &+ Packet.point), color: color(at: corner))
        }
    }

    private func tile(at packet: UInt32) -> [ScreenShape.Corner] {
        let first = pair(at: packet &+ Packet.tilePoint), size = pair(at: packet &+ Packet.tileSize)
        let color = color(at: packet &+ Packet.firstCorner)
        return [first, first &+ [size.x, 0], first &+ [0, size.y], first &+ size].map {
            ScreenShape.Corner(point: $0, color: color)
        }
    }

    private func pair(at address: UInt32) -> SIMD2<Int> {
        [memory.signedHalf(address), memory.signedHalf(address &+ 2)]
    }

    private func color(at address: UInt32) -> SIMD3<Int> {
        [Int(memory.byte(address)), Int(memory.byte(address &+ 1)), Int(memory.byte(address &+ 2))]
    }
}
