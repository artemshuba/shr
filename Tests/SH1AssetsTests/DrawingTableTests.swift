import Testing
@testable import SH1Assets

/// The ordering tables that the functions of a map fill.
struct DrawingTableTests {
    private static let world: UInt32 = 0x800b_52b8, cover: UInt32 = 0x800b_5230
    /// Free memory for packets.
    private static let packets: UInt32 = 0x801f_0000
    /// `TILE`, the last byte of its first word.
    private static let tile: UInt32 = 0x62 << 24
    /// `DR_TPAGE` with a mode that adds, and with one that takes away.
    private static let adds: UInt32 = 0xe100_0020, subtracts: UInt32 = 0xe100_0040

    private var memory = ConsoleMemory()

    /// The chip begins at the back. Of two packets in one place the later one comes first.
    @Test mutating func chipGoesFromTheBackToTheFront() {
        link(0, at: 3)
        link(1, at: 700)
        link(2, at: 3)
        DrawingTable.link(Self.packets &+ 3 * 64, to: Self.cover, in: &memory)

        let table = DrawingTable(memory: memory)
        #expect(table.world().map(\.place) == [700, 3, 3])
        #expect(table.world().map { ($0.address &- Self.packets) / 64 } == [1, 2, 0])
        #expect(table.cover().map(\.address) == [Self.packets &+ 3 * 64])

        DrawingTable.clear(in: &memory)
        #expect(DrawingTable(memory: memory).world().isEmpty && DrawingTable(memory: memory).cover().isEmpty)
    }

    /// A shape mixes as the last mode before it says. Only the very first place comes after the brightness screen.
    @Test mutating func shapesTakeTheModeBeforeThem() {
        shape(0, color: 0x10_2030, mode: Self.adds, at: 640)
        shape(2, color: 0x40_4040, mode: Self.subtracts, at: 2)
        shape(4, color: 0x01_0101, mode: Self.subtracts, at: 0)
        // It would change nothing.
        shape(6, color: 0, mode: Self.adds, at: 5)

        let shapes = ScreenShapeReader(memory: memory).read()
        #expect(shapes.map(\.subtracts) == [false, true, true])
        #expect(shapes.map(\.isLast) == [false, false, true])
        #expect(shapes.map(\.depth) == [20, 0, 0])
        #expect(shapes.first?.corners.first?.color == [0x30, 0x20, 0x10])
        #expect(shapes.first?.corners.map(\.point) == [[-160, -112], [160, -112], [-160, 112], [160, 112]])
    }

    /// A tile over the whole screen with its mode, which the chip has to read first.
    private mutating func shape(_ index: UInt32, color: UInt32, mode: UInt32, at place: UInt32) {
        let packet = Self.packets &+ index * 64
        memory.write(Self.tile | color, at: packet &+ 4)
        memory.write(UInt16(bitPattern: -160), at: packet &+ 8)
        memory.write(UInt16(bitPattern: -112), at: packet &+ 10)
        memory.write(UInt16(320), at: packet &+ 12)
        memory.write(UInt16(224), at: packet &+ 14)
        link(index, at: place)
        memory.write(mode, at: packet &+ 64 &+ 4)
        link(index + 1, at: place)
    }

    private mutating func link(_ index: UInt32, at place: UInt32) {
        DrawingTable.link(Self.packets &+ index * 64, to: Self.world &+ 4 * place, in: &memory)
    }
}
