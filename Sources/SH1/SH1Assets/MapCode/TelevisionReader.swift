import simd

/// Reads the televisions of the mall from the packets that func_800D7718 of MAP4_S03 has left for the chip that draws.
///
/// The function projects the four corners of each screen and leaves one packet for it. The big screen gets four, because
/// the chip bends the picture on a large surface, which SHR does not.
enum TelevisionReader {
    /// `POLY_FT4`
    private enum Packet {
        static let code: UInt32 = 0x2c, words: UInt32 = 9
        /// From one corner to the next one, and where the coordinates of its texel begin.
        static let step: UInt32 = 8, firstCorner: UInt32 = 8, texel: UInt32 = 4
        static let palette: UInt32 = 14, page: UInt32 = 22
        /// The number of a page without the way in which it mixes with the picture.
        static let pageMask = 0x1f
    }

    private static let cornerCount = 4
    /// Q12(160.0f), Q12(0.0f), Q12(40.0f): what func_800D7718 counts the corners from. Metres
    private static let origin = SIMD3<Float>(160, 0, 40)
    /// Q8
    private static let metre: Float = 256

    /// - Parameter points: What the function has asked the GTE to project.
    static func screens(_ points: [GeometryEngine.Projection], in memory: ConsoleMemory) -> [TelevisionScreen] {
        let packets = packets(in: memory)
        var rest = packets[...], screens = [TelevisionScreen]()
        for first in stride(from: 0, through: points.count - cornerCount, by: cornerCount) {
            let corners = Array(points[first..<first + cornerCount])
            // Each corner of a screen belongs to a packet of its own, or all of them to the same one.
            let parts = [1, cornerCount].first { count in
                rest.count >= count
                    && corners.indices.allSatisfy {
                        place(of: $0, at: rest[rest.startIndex + (count == 1 ? 0 : $0)], in: memory)
                            == corners[$0].place
                    }
            }
            // A screen behind the camera leaves none.
            guard let parts else { continue }

            let own = Array(rest.prefix(parts))
            rest = rest.dropFirst(parts)
            screens += screen(corners, packets: own, in: memory).map { [$0] } ?? []
        }
        return screens
    }

    private static func packets(in memory: ConsoleMemory) -> [UInt32] {
        let end = memory.word(ConsoleLayout.Address.packetPointer)
        var packets = [UInt32](), address = ConsoleLayout.Address.packets
        while address < end {
            if memory.word(address &+ 4) >> 24 == Packet.code { packets.append(address) }
            address &+= 4 * (memory.word(address) >> 24 + 1)
        }
        return packets
    }

    private static func place(of corner: Int, at packet: UInt32, in memory: ConsoleMemory) -> SIMD2<Int> {
        let address = packet &+ Packet.firstCorner &+ Packet.step * UInt32(corner)
        return [memory.signedHalf(address), memory.signedHalf(address &+ 2)]
    }

    private static func screen(
        _ points: [GeometryEngine.Projection], packets: [UInt32], in memory: ConsoleMemory
    ) -> TelevisionScreen? {
        let packet = packets[0], page = Int(memory.half(packet &+ Packet.page)) & Packet.pageMask
        guard let start = TelevisionSheets.start(page: page, palette: Int(memory.half(packet &+ Packet.palette))) else {
            return nil
        }

        let corners = points.indices.map { index in
            let owner = packets.count == 1 ? packet : packets[index]
            let texel = memory.half(
                owner &+ Packet.firstCorner &+ Packet.step * UInt32(index) &+ Packet.texel)
            return TelevisionScreen.Corner(
                place: (origin + SIMD3<Float>(points[index].point) / metre) * [1, -1, -1],
                texel: SIMD2<Float>(start &+ [Int(texel & 0xff), Int(texel >> 8)]))
        }
        return TelevisionScreen(corners: corners, light: Int(memory.byte(packet &+ 4)))
    }
}
