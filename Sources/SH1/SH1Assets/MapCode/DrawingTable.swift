/// The ordering tables of the console, where the functions of a map link what they draw. The chip goes through them from
/// the back to the front.
struct DrawingTable {
    /// A packet in its table.
    struct Entry {
        let address: UInt32
        /// How far back it is. Zero is the front, and the world has ``placesPerMetre`` of them.
        let place: Int
    }

    /// `GsOT.length` of the world and of what lies over it, as places. `g_OtTags1` and `g_OtTags0` hold them.
    private enum Table {
        static let world: UInt32 = 0x800b_52b8, worldPlaces: UInt32 = 2048
        static let cover: UInt32 = 0x800b_5230, coverPlaces: UInt32 = 16
    }

    /// The console sorts by an eighth of a depth in Q8.
    static let placesPerMetre: Float = 32

    /// The lower three bytes of a tag, which link to the next packet, and the segment that the pointers of a map have.
    private static let link: UInt32 = 0xff_ffff, segment: UInt32 = 0x8000_0000
    /// More than fit in the memory for packets. A broken chain ends here.
    private static let mostPackets = 0x4000

    let memory: ConsoleMemory

    /// GsClearOt. Nothing is linked any more.
    static func clear(in memory: inout ConsoleMemory) {
        for place in 0..<Table.worldPlaces { memory.write(UInt32(0), at: Table.world &+ 4 * place) }
        for place in 0..<Table.coverPlaces { memory.write(UInt32(0), at: Table.cover &+ 4 * place) }
    }

    /// AddPrim
    static func link(_ packet: UInt32, to place: UInt32, in memory: inout ConsoleMemory) {
        let first = memory.word(place), tag = memory.word(packet)
        memory.write(tag & ~link | first & link, at: packet)
        memory.write(first & ~link | packet & link, at: place)
    }

    /// What lies in the world, in the order in which the chip draws it.
    func world() -> [Entry] { entries(of: Table.world, count: Table.worldPlaces) }

    /// What lies over the whole picture of the world.
    func cover() -> [Entry] { entries(of: Table.cover, count: Table.coverPlaces) }

    private func entries(of table: UInt32, count: UInt32) -> [Entry] {
        var entries = [Entry]()
        for place in (0..<count).reversed() {
            var next = memory.word(table &+ 4 * place) & Self.link
            while next != 0 && entries.count < Self.mostPackets {
                let address = Self.segment | next
                entries.append(Entry(address: address, place: Int(place)))
                next = memory.word(address) & Self.link
            }
        }
        return entries
    }
}
